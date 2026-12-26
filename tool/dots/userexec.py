"""User phase: backups, symlinks, user units and reloads. State is saved after every item."""

from __future__ import annotations

import errno
import json
import os
import shutil
import subprocess
from pathlib import Path
from typing import Callable

from .model import Ctx, DotsError
from .pkgmgr import PackageDb, install_argv
from .plan import Action, Plan, origin_for, record_of, reload_commands
from .state import State, now_iso, write_json_atomic

Say = Callable[[str], None]
RELOAD_TIMEOUT = 30


class Backups:
    """One directory per run below $STATE_DIR/backups; entries are moved there, never deleted."""

    def __init__(self, ctx: Ctx, stamp: str):
        self.ctx = ctx
        self.dir = ctx.state_dir / "backups" / stamp
        self.index_path = self.dir / "index.json"
        self.entries: list[dict[str, str]] = []

    def stash(self, path: Path, item_id: str) -> Path:
        shown = self.ctx.display(path)
        rel = ("home/" + shown[2:]) if shown.startswith("~/") else ("root" + shown if shown.startswith("/") else "other/" + path.name)
        dest = self.dir / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        move(path, dest)
        self.entries.append({"id": item_id, "original": str(path), "backup": str(dest), "time": now_iso()})
        write_json_atomic(self.index_path, {"entries": self.entries})
        return dest


def move(src: Path, dst: Path) -> None:
    try:
        os.rename(src, dst)
    except OSError as exc:
        if exc.errno != errno.EXDEV:
            raise
        shutil.move(str(src), str(dst))


def restore(backup: str, dst: Path, say: Say) -> None:
    b = Path(backup)
    if not backup:
        return
    if not os.path.lexists(b):
        say(f"    backup {backup} is gone; nothing restored")
        return
    if os.path.lexists(dst):
        say(f"    {dst} is in use; backup left at {backup}")
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    move(b, dst)
    mark_restored(b, dst)
    say(f"    restored {dst} from {backup}")


def mark_restored(backup: Path, dst: Path) -> None:
    for parent in backup.parents:
        index = parent / "index.json"
        if index.is_file():
            data = json.loads(index.read_text(encoding="utf-8"))
            for e in data.get("entries", []):
                if e.get("backup") == str(backup):
                    e["restored"] = now_iso()
            write_json_atomic(index, data)
            return


def list_backups(ctx: Ctx) -> list[str]:
    base = ctx.state_dir / "backups"
    rows = []
    if not base.is_dir():
        return rows
    for run in sorted(base.iterdir()):
        index = run / "index.json"
        if not index.is_file():
            continue
        for e in json.loads(index.read_text(encoding="utf-8")).get("entries", []):
            restored = " (restored)" if e.get("restored") else ""
            rows.append(f"{run.name}  {e['original']} -> {e['backup']}{restored}")
    return rows


def symlink_atomic(src: str, dst: Path) -> None:
    tmp = dst.with_name(f".{dst.name}.dots-new")
    if os.path.lexists(tmp):
        os.unlink(tmp)
    os.symlink(src, tmp)
    os.replace(tmp, dst)


def run_tool(ctx: Ctx, argv: list[str]) -> None:
    tool = ctx.tool(argv[0])
    if tool is None:
        raise DotsError(f"{argv[0]} not found" + (" in DOTS_BIN_DIR" if ctx.fake else ""))
    proc = subprocess.run([tool, *argv[1:]], env=ctx.child_env())
    if proc.returncode != 0:
        raise DotsError(f"{' '.join(argv)} exited with {proc.returncode}")


def record_adoptions(plan: Plan, state: State) -> None:
    for a in plan.actions:
        if a.adopt:
            state.record(a.pack, a.id, record_of(a, origin_for(a, state)))
        elif a.op == "?" and a.data.get("forget") and not a.data.get("skipped"):
            state.forget(a.pack, a.id)


def user_order(actions: list[Action]) -> list[Action]:
    """Removals first, disabling units before their files go; then additions, creating links
    before enabling units, since a pack may link the unit file it enables."""
    removals = [a for a in actions if a.op == "-"]
    additions = [a for a in actions if a.op != "-"]
    return ([a for a in removals if a.kind == "unit"] + [a for a in removals if a.kind != "unit"]
            + [a for a in additions if a.kind != "unit"] + [a for a in additions if a.kind == "unit"])


def run_user_phase(plan: Plan, state: State, say: Say) -> list[str]:
    ctx = plan.ctx
    backups = Backups(ctx, plan.stamp)
    errors = []
    reloaded = False
    for a in user_order(plan.phase("user")):
        if a.kind == "unit" and a.op != "-" and not reloaded:
            # systemd --user only sees unit files linked a moment ago after a reload.
            reloaded = True
            try:
                run_tool(ctx, ["systemctl", "--user", "daemon-reload"])
            except DotsError as exc:
                say(f"  warning: {exc}")
        try:
            backup = apply_user_action(a, ctx, state, backups, say)
        except (OSError, DotsError) as exc:
            errors.append(f"{a.pack}: {a.label}: {exc}")
            say(f"  failed: {a.label}: {exc}")
            continue
        if a.data.get("forget"):
            state.forget(a.pack, a.id)
        else:
            state.record(a.pack, a.id, record_of(a, origin_for(a, state), backup))
        state.save()
        a.done = True
        say(f"  {a.op} {a.label}")
    return errors


def try_command(ctx: Ctx, argv: tuple[str, ...], timeout: int) -> tuple[bool, str]:
    tool = ctx.tool(argv[0])
    if tool is None:
        return False, f"{argv[0]} not found"
    try:
        proc = subprocess.run([tool, *argv[1:]], env=ctx.child_env(), capture_output=True, text=True, errors="replace", timeout=timeout)
    except subprocess.TimeoutExpired:
        return False, f"timed out after {timeout}s"
    except OSError as exc:
        return False, str(exc)
    if proc.returncode == 0:
        return True, "exit 0"
    tail = (proc.stderr or proc.stdout).strip().splitlines()[-1:] or [""]
    return False, f"exit {proc.returncode} {tail[0]}".rstrip()


def run_reloads(plan: Plan, say: Say) -> None:
    """Restart the user units and reload the running programs of the packs whose links changed."""
    for argv in reload_commands(plan, {a.pack for a in plan.actions if a.kind == "link" and a.done}):
        ok, detail = try_command(plan.ctx, argv, RELOAD_TIMEOUT)
        say(f"  reload: {' '.join(argv)}" if ok else f"warning: reload failed: {' '.join(argv)}: {detail}")


def apply_user_action(a: Action, ctx: Ctx, state: State, backups: Backups, say: Say) -> str:
    d = a.data
    dst = Path(d["dst"]) if "dst" in d else None
    backup = ""
    if a.op == "-":
        undo_user_action(a, ctx, backups, say)
        return ""
    if a.kind == "link":
        assert dst is not None
        if d.get("backup"):
            backup = str(backups.stash(dst, a.id))
            # Record the backup before creating anything, so uninstall can restore it if creation fails.
            state.record(a.pack, a.id, record_of(a, "replaced", backup))
            state.save()
        dst.parent.mkdir(parents=True, exist_ok=True)
        symlink_atomic(d["src"], dst)
        return backup
    if a.kind == "unit":
        run_tool(ctx, ["systemctl", "--user", "enable", *(["--now"] if d["now"] else []), "--", d["name"]])
        return ""
    raise DotsError(f"cannot run {a.kind} in the user phase")


def undo_user_action(a: Action, ctx: Ctx, backups: Backups, say: Say) -> None:
    d = a.data
    if a.kind == "link":
        dst = Path(d["dst"])
        if d.get("stash"):
            backups.stash(dst, a.id)
        elif d.get("absent"):
            if os.path.lexists(dst):
                raise DotsError(f"{dst} appeared since the plan; left alone")
        else:
            if not dst.is_symlink() or os.readlink(dst) != d.get("link"):
                raise DotsError(f"{dst} changed since the plan; left alone")
            os.unlink(dst)
        restore(d.get("restore", ""), dst, say)
    elif a.kind == "unit":
        run_tool(ctx, ["systemctl", "--user", "disable", "--now", "--", d["name"]])
    else:
        raise DotsError(f"cannot undo {a.kind} in the user phase")


def run_aur_phase(plan: Plan, state: State, say: Say) -> list[str]:
    acts = [a for a in plan.phase("aur") if a.op == "+"]
    if not acts:
        return []
    helper = plan.target.aur_helper
    names = [a.data["name"] for a in acts]
    say(f"AUR: {helper} {' '.join(names)}")
    errors = []
    try:
        run_tool(plan.ctx, install_argv(helper, names))
    except DotsError as exc:
        errors.append(str(exc))
    installed = PackageDb(plan.ctx).pacman
    for a in acts:
        if a.data["name"] in installed:
            state.record(a.pack, a.id, record_of(a, "installed"))
        else:
            errors.append(f"AUR package {a.data['name']} is not installed")
    state.save()
    return errors
