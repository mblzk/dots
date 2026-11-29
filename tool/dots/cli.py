from __future__ import annotations

import argparse
import os
import shutil
import sys
from pathlib import Path
from typing import Mapping

from . import docs
from .model import Ctx, DotsError, Repo
from .validate import expand_collection, load_repo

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
    priv = environ.get("DOTS_PRIV") or next((p for p in ("sudo", "run0", "doas") if shutil.which(p)), None)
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

    sp = sub.add_parser("list", parents=[common], help="list packs, collections, targets, installed packs, backups")
    sp.add_argument("what", nargs="?", default="packs", choices=("packs", "collections", "targets", "installed", "backups"))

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
            flag = " (abstract)" if t.abstract else ""
            parent = f" <- {t.inherits}" if t.inherits else ""
            print(f"{t.id}{flag}{parent}: {t.description}")
    elif args.what == "installed":
        from .state import State

        st = State.load(ctx.state_dir)
        if not st.packs:
            print("nothing installed (no state)")
        for name in st.packs:
            print(f"{name}: {len(st.packs[name]['items'])} item(s)")
    elif args.what == "backups":
        from .userexec import list_backups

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


def not_yet(repo: Repo, ctx: Ctx, args: argparse.Namespace) -> int:
    raise DotsError(f"'{args.cmd}' is not implemented yet")


HANDLERS = {
    "list": cmd_list,
    "docs": cmd_docs,
    "plan": not_yet,
    "apply": not_yet,
    "doctor": not_yet,
    "uninstall": not_yet,
}
