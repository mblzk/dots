from __future__ import annotations

import argparse
import os
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping

from . import docs, doctor, rootbatch
from .model import BASE_STYLE, CONFIGS, PRIV_TOOLS, SYSTEM_PATH, Ctx, DotsError, Repo, Style, Target
from .pkgmgr import PackageDb
from .plan import Plan, build_plan, build_uninstall, origin_for, record_of, render
from .probes import Prober
from .state import State, locked, validate_state
from .target import Selection, detect, get_style, get_target, resolve_selection, select
from .userexec import list_backups, record_adoptions, run_aur_phase, run_reloads, run_user_phase
from .validate import expand_collection, load_repo, unused_in_style

TOOL_ROOT = Path(__file__).resolve().parents[2]
COMMANDS = ("plan", "apply", "doctor", "uninstall", "list", "docs")


def build_ctx(args: argparse.Namespace, environ: Mapping[str, str], manifest_root: Path) -> Ctx:
    def pick(flag: str | None, var: str, default: str | None = None) -> str | None:
        return flag or environ.get(var) or default

    home_s = pick(args.home, "DOTS_HOME")
    home = Path(home_s or environ.get("HOME") or os.path.expanduser("~"))
    root = Path(pick(args.root, "DOTS_ROOT", "/") or "/")
    bin_s = environ.get("DOTS_BIN_DIR")
    state_s = pick(args.state_dir, "DOTS_STATE_DIR")
    if state_s is None:
        base = environ.get("XDG_STATE_HOME") if not home_s else None
        state_s = str(Path(base or home / ".local/state") / "dotfiles")
    repo = Path(pick(args.repo, "DOTS_REPO", str(manifest_root)) or manifest_root)
    for label, p in (("--home", home), ("--root", root), ("--state-dir", Path(state_s)), ("--repo", repo)):
        if not p.is_absolute():
            raise DotsError(f"{label} must be an absolute path: {p}")
    if root != Path("/") and not bin_s:
        raise DotsError("--root other than / needs DOTS_BIN_DIR (stub tools); refusing to touch the real system")
    wanted = environ.get("DOTS_PRIV")
    if wanted and wanted not in PRIV_TOOLS:
        raise DotsError(f"DOTS_PRIV must be one of {', '.join(PRIV_TOOLS)}, not {wanted!r}")
    found = (shutil.which(p, path=SYSTEM_PATH) for p in ([wanted] if wanted else PRIV_TOOLS))
    priv = next((p for p in found if p), None)
    return Ctx(
        manifest_root=manifest_root,
        repo=repo.resolve(),
        home=home,
        root=root,
        state_dir=Path(state_s),
        bin_dir=Path(bin_s) if bin_s else None,
        priv=priv,
    )


def parser() -> argparse.ArgumentParser:
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--home", help="act on this home directory (env DOTS_HOME)")
    common.add_argument("--root", help="act on this root filesystem, tests only (env DOTS_ROOT)")
    common.add_argument("--state-dir", help="state directory (env DOTS_STATE_DIR)")
    common.add_argument("--repo", help="take link and file sources from this checkout (env DOTS_REPO)")

    p = argparse.ArgumentParser(prog="dots", description="Install and configure packs of dotfiles for a target.")
    sub = p.add_subparsers(dest="cmd", metavar="COMMAND")

    def selection(sp: argparse.ArgumentParser) -> None:
        sp.add_argument("packs", nargs="*", metavar="PACK")
        sp.add_argument("-c", "--collection", action="append", default=[], metavar="COLL")
        sp.add_argument("--target", metavar="T")
        sp.add_argument("--style", metavar="S", help=f"switch the whole machine to this style ({BASE_STYLE} = plain configs/)")
        sp.add_argument("--allow-repo-move", action="store_true", help="accept that state points at another checkout")

    sp = sub.add_parser("plan", parents=[common], help="show what apply would do (default)")
    selection(sp)
    sp.add_argument("--full-diff", action="store_true")
    sp.add_argument("--show-root-script", action="store_true")

    sp = sub.add_parser("apply", parents=[common], help="make the system match the plan")
    selection(sp)
    sp.add_argument("--yes", action="store_true", help="do not ask for confirmation")
    sp.add_argument("--user-only", action="store_true", help="skip everything that needs root")
    sp.add_argument("--aur", action="store_true", help="also install AUR packages with the target's aur_helper")
    sp.add_argument("--sysupgrade", action="store_true", help="pacman -Syu instead of -S")

    sp = sub.add_parser("doctor", parents=[common], help="check installed packs")
    sp.add_argument("packs", nargs="*", metavar="PACK")
    sp.add_argument("--target", metavar="T")
    sp.add_argument("-v", "--verbose", action="store_true")

    sp = sub.add_parser("uninstall", parents=[common], help="undo what dots did for packs")
    sp.add_argument("packs", nargs="+", metavar="PACK")
    sp.add_argument("--dry-run", action="store_true")
    sp.add_argument("--yes", action="store_true")
    sp.add_argument("--remove-packages", action="store_true")
    sp.add_argument("--force", action="store_true", help="also remove modified items (they are backed up)")

    sp = sub.add_parser("list", parents=[common], help="list packs, collections, targets, styles, installed packs, backups")
    sp.add_argument("what", nargs="?", default="packs", choices=("packs", "collections", "targets", "styles", "installed", "backups"))

    sp = sub.add_parser("docs", parents=[common], help="regenerate docs/PACKS.md")
    sp.add_argument("--check", action="store_true", help="fail if docs are stale or incomplete")
    return p


def cmd_list(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    if args.what == "packs":
        width = max((len(n) for n in repo.packs), default=0)
        for name, pack in sorted(repo.packs.items()):
            print(f"{name:<{width}}  {pack.description}")
    elif args.what == "collections":
        for name in sorted(repo.collections):
            print(f"{name}: {' '.join(expand_collection(repo, name))}")
    elif args.what == "targets":
        for t in sorted(repo.targets.values(), key=lambda t: t.id):
            print(f"{t.id}: {t.description}")
    elif args.what == "styles":
        print(f"{BASE_STYLE}: {CONFIGS}, used wherever a style has nothing of its own")
        for name, style in repo.styles.items():
            print(f"{name}: " + (f"broken: {style.problem}" if style.problem else style.description))
    elif args.what == "installed":
        st = load_state(ctx)
        if not st.packs:
            print("nothing installed (no state)")
        for name in st.packs:
            print(f"{name}: {len(st.packs[name]['items'])} item(s)")
    elif args.what == "backups":
        rows = list_backups(ctx)
        if not rows:
            print("no backups")
        for line in rows:
            print(line)
    return 0


def cmd_docs(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    if args.check:
        problems = docs.check(repo)
        for p in problems:
            print(f"docs: {p}", file=sys.stderr)
        return 1 if problems else 0
    print(f"wrote {docs.write(repo)}")
    return 0


def main(argv: list[str], *, manifest_root: Path | None = None, environ: Mapping[str, str] | None = None) -> int:
    environ = os.environ if environ is None else environ
    if not argv or (argv[0] not in COMMANDS and argv[0] not in ("-h", "--help")):
        argv = ["plan", *argv]
    args = parser().parse_args(argv)
    try:
        if os.geteuid() == 0:
            raise DotsError("do not run dots as root; it asks for privileges when needed")
        root = (manifest_root or TOOL_ROOT).resolve()
        ctx = build_ctx(args, environ, root)
        repo = load_repo(root)
        handler = HANDLERS[args.cmd]
        return handler(repo, ctx, args)
    except DotsError as exc:
        print(f"dots: error: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("dots: interrupted", file=sys.stderr)
        return 130


def load_state(ctx: Ctx) -> State:
    state = State.load(ctx.state_dir)
    validate_state(state, ctx)
    return state


def say(msg: str) -> None:
    print(msg, flush=True)


def check_repo_guard(state: State, ctx: Ctx, allow: bool) -> None:
    if state.repo_root and state.repo_root != str(ctx.repo) and not allow:
        raise DotsError(
            f"state was written for the checkout {state.repo_root}, but this is {ctx.repo}. "
            "Run dots from that checkout, or pass --allow-repo-move to relink everything here."
        )


def pick_target(repo: Repo, state: State, prober: Prober, flag: str | None) -> tuple[Target, str]:
    if flag:
        return get_target(repo, flag), "--target"
    if state.target:
        return get_target(repo, state.target), "state"
    return detect(repo, prober), "detected"


def pick_selection(repo: Repo, state: State, target: Target, packs: list[str], colls: list[str]) -> tuple[Selection, str]:
    if packs or colls:
        return select(repo, packs, colls), "arguments"
    if state.selection:
        return remembered(repo, state), "state"
    if not target.default_collection:
        raise DotsError(f"target {target.id} has no default_collection; name packs or -c COLLECTION")
    return select(repo, [], [target.default_collection]), f"default collection {target.default_collection}"


def remembered(repo: Repo, state: State) -> Selection:
    return Selection([], [p for p in state.selection if p in repo.packs])


def pick_style(repo: Repo, state: State, target: Target, flag: str | None) -> tuple[Style, str]:
    if flag:
        return get_style(repo, flag), "--style"
    if state.style:
        return get_style(repo, state.style), "state"
    return get_style(repo, target.style), "default"


@dataclass
class Session:
    plan: Plan
    style: Style
    header: str
    prober: Prober


def prepare(repo: Repo, ctx: Ctx, args: argparse.Namespace, state: State, *, guard: bool = True) -> Session:
    if guard:
        check_repo_guard(state, ctx, getattr(args, "allow_repo_move", False))
    prober = Prober(repo, ctx)
    target, how_t = pick_target(repo, state, prober, args.target)
    sel, how_s = pick_selection(repo, state, target, getattr(args, "packs", []), getattr(args, "collection", []))
    style, how_y = pick_style(repo, state, target, getattr(args, "style", None))
    if style.name != BASE_STYLE and not (ctx.repo / "styles" / style.name).is_dir():
        raise DotsError(f"style {style.name!r} does not exist in {ctx.repo}")
    if how_s == "arguments" and (how_y == "--style" or style.name != (state.style or BASE_STYLE)):
        # A style belongs to the machine: switching covers everything installed, not only what was named.
        sel.via_collection += [p for p in remembered(repo, state).names if p not in sel.names]
    resolved, warnings = resolve_selection(repo, sel, target, style, prober)
    plan = build_plan(ctx, target, resolved, state, PackageDb(ctx))
    if guard and not state.repo_root and not getattr(args, "allow_repo_move", False):
        others = sorted({a.data["other_checkout"] for a in plan.actions if a.data.get("other_checkout")})
        if others:
            raise DotsError(
                f"your links point into another checkout ({', '.join(others)}), not {ctx.repo}. "
                f"Run dots from there (or pass --repo {others[0]}), or pass --allow-repo-move to relink them here."
            )
    if style.name != BASE_STYLE:
        warnings += unused_in_style(repo, style.name)
    plan.warnings = warnings + plan.warnings
    plan.orphans = [p for p in state.packs if p not in repo.packs]
    if how_s == "state" and target.default_collection:
        missing = [p for p in expand_collection(repo, target.default_collection) if p not in {r.name for r in resolved}]
        if missing:
            plan.hints.append(f"collection {target.default_collection} also has {', '.join(missing)}; add with: ./dots apply {' '.join(missing)}")
    styled = [r.name for r in resolved if r.styled]
    header = (
        f"target: {target.id} ({how_t})\n"
        f"repo:   {ctx.repo}\n"
        f"packs:  {' '.join(r.name for r in resolved) or '(none)'} ({how_s})\n"
        f"style:  {style.name} ({how_y})"
    )
    if style.name != BASE_STYLE:
        rest = [r.name for r in resolved if not r.styled]
        header += f"; own version: {' '.join(styled) or '(none)'}; {BASE_STYLE}: {' '.join(rest) or '(none)'}"
    return Session(plan, style, header, prober)


def cmd_plan(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    state = load_state(ctx)
    sess = prepare(repo, ctx, args, state)
    plan = sess.plan
    say(sess.header)
    say(render(plan, full_diff=args.full_diff))
    if args.show_root_script:
        show_root_script(plan)
    if plan.errors:
        return 1
    return 2 if plan.changes() else 0


def show_root_script(plan: Plan) -> None:
    script = rootbatch.build_script(plan.actions, plan.ctx, plan.target)
    say("root script:" if script else "root script: (nothing needs root)")
    if script:
        say(script.rstrip("\n"))


def skip_actions(plan: Plan, args: argparse.Namespace) -> None:
    for a in plan.actions:
        if not a.is_change:
            continue
        if a.phase == "root" and args.user_only:
            a.op, a.note = "?", "skipped: --user-only"
        elif a.phase == "aur" and (not args.aur or args.user_only):
            a.op, a.note = "?", "skipped: needs --aur"
        else:
            continue
        a.data = {**a.data, "skipped": True}


def confirm(args: argparse.Namespace, question: str) -> None:
    if args.yes:
        return
    if not sys.stdin.isatty():
        raise DotsError("not a terminal; pass --yes to proceed without confirmation")
    if input(f"{question} [y/N] ").strip().lower() not in ("y", "yes"):
        raise DotsError("aborted")


def cmd_apply(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    with locked(ctx.state_dir):
        state = load_state(ctx)
        sess = prepare(repo, ctx, args, state)
        plan = sess.plan
        skip_actions(plan, args)
        say(sess.header)
        say(render(plan))
        if plan.errors:
            return 1
        selection = list(dict.fromkeys(state.selection + [r.name for r in plan.packs]))
        meta_changed = (state.repo_root, state.target, state.style, state.selection) != (str(ctx.repo), plan.target.id, sess.style.name, selection)
        forgets = [a for a in plan.actions if a.op == "?" and a.data.get("forget")]
        if not plan.changes() and not plan.adoptions() and not forgets and not meta_changed:
            say("nothing to do")
            return 0
        if plan.changes():
            confirm(args, "Apply these changes?")
        record_adoptions(plan, state)
        # The new style counts only once root is done: a stopped switch must not look like a finished one.
        state.set_meta(ctx.repo, plan.target.id, state.style, selection)
        state.save()
        if plan.changes():
            say("applying:")
        errors = run_root_phase(plan, state, args)
        if errors:
            for e in errors:
                say(f"error: {e}")
            say("stopped before the user phase; nothing in your home was changed")
            return 1
        state.set_meta(ctx.repo, plan.target.id, sess.style.name, selection)
        state.save()
        errors += run_aur_phase(plan, state, say)
        errors += run_user_phase(plan, state, say)
        run_reloads(plan, say)
        print_notes(plan)
        for e in errors:
            say(f"error: {e}")
        post_doctor(repo, ctx, args, state)
        return 1 if errors else 0


def post_doctor(repo: Repo, ctx: Ctx, args: argparse.Namespace, state: State) -> None:
    sess = prepare(repo, ctx, argparse.Namespace(target=None, packs=[], collection=[]), state, guard=False)
    text, _ = doctor.render(doctor.run(sess.plan, sess.prober, state), verbose=False)
    say(text)


def cmd_doctor(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    state = load_state(ctx)
    sess = prepare(repo, ctx, args, state, guard=False)
    say(sess.header)
    results = doctor.run(sess.plan, sess.prober, state)
    if state.repo_root and state.repo_root != str(ctx.repo):
        results.insert(0, doctor.Result("-", "repo", "error", False, f"state belongs to {state.repo_root}", "use that checkout"))
    text, errors = doctor.render(results, args.verbose)
    say(text)
    return 1 if errors else 0


def cmd_uninstall(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    with locked(ctx.state_dir):
        state = load_state(ctx)
        unknown = [p for p in args.packs if p not in state.packs]
        if unknown:
            raise DotsError(f"not installed: {', '.join(unknown)} (see: dots list installed)")
        for other in state.packs:
            if other in args.packs or other not in repo.packs:
                continue
            needs = [p for p in repo.packs[other].requires if p in args.packs]
            if needs and not args.force:
                raise DotsError(f"{other} requires {', '.join(needs)}; uninstall {other} too, or pass --force")
        target = get_target(repo, state.target) if state.target else detect(repo, Prober(repo, ctx))
        plan = build_uninstall(ctx, target, args.packs, state, PackageDb(ctx), force=args.force, remove_packages=args.remove_packages)
        say(f"uninstall: {' '.join(args.packs)} (target {target.id})")
        say(render(plan))
        if args.dry_run:
            return 0
        if plan.changes():
            confirm(args, "Uninstall?")
        errors = run_root_phase(plan, state, args)
        if not errors:
            errors += run_user_phase(plan, state, say)
        for a in plan.actions:
            if a.op == "?":
                state.forget(a.pack, a.id)
        for name in args.packs:
            if not state.packs.get(name, {}).get("items"):
                state.drop_pack(name)
        state.save()
        for e in errors:
            say(f"error: {e}")
        return 1 if errors else 0


def run_root_phase(plan: Plan, state: State, args: argparse.Namespace) -> list[str]:
    script = rootbatch.build_script(plan.actions, plan.ctx, plan.target, sysupgrade=getattr(args, "sysupgrade", False))
    if script is None:
        return []
    ctx = plan.ctx
    say("root phase: " + ("fake root, running as you" if ctx.fake else f"running one batch through {ctx.priv}"))
    code, done = rootbatch.run(script, ctx)
    for a in plan.phase("root"):
        if a.id not in done:
            continue
        if a.data.get("forget"):
            state.forget(a.pack, a.id)
        else:
            state.record(a.pack, a.id, record_of(a, origin_for(a, state), a.data.get("backup", "") if a.kind == "file" else ""))
        say(f"  {a.op} {a.label}")
    state.save()
    if code != 0:
        return [f"root phase failed (exit {code}); {len(done)} finished step(s) were recorded"]
    missing = [a.label for a in plan.phase("root") if a.id not in done]
    if missing:
        return [f"root phase did not confirm: {', '.join(missing)}"]
    return []


def print_notes(plan: Plan) -> None:
    if any(a.kind == "group" for a in plan.changes()):
        say("note: group membership changes take effect after you log out and back in")
    changed = {a.pack for a in plan.changes()}
    for res in plan.packs:
        if res.name in changed:
            for note in res.pack.notes:
                say(f"note ({res.name}): {note}")


HANDLERS = {
    "list": cmd_list,
    "docs": cmd_docs,
    "plan": cmd_plan,
    "apply": cmd_apply,
    "doctor": cmd_doctor,
    "uninstall": cmd_uninstall,
}
