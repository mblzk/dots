"""Read-only inspection of the filesystem."""

from __future__ import annotations

import hashlib
import os
import stat
from dataclasses import dataclass
from pathlib import Path

from .model import Ctx


@dataclass(frozen=True)
class PathInfo:
    path: Path
    exists: bool
    is_link: bool = False
    link_target: str | None = None
    realpath: str | None = None
    kind: str = "missing"
    sha: str | None = None
    mode: int | None = None
    uid: int | None = None
    gid: int | None = None


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def inspect(path: Path) -> PathInfo:
    try:
        st = path.lstat()
    except FileNotFoundError:
        return PathInfo(path, False)
    if stat.S_ISLNK(st.st_mode):
        return PathInfo(path, True, True, os.readlink(path), os.path.realpath(path), "link", uid=st.st_uid, gid=st.st_gid)
    kind = "dir" if stat.S_ISDIR(st.st_mode) else "file" if stat.S_ISREG(st.st_mode) else "other"
    sha = sha256_file(path) if kind == "file" else None
    return PathInfo(path, True, False, None, os.path.realpath(path), kind, sha, stat.S_IMODE(st.st_mode), st.st_uid, st.st_gid)


def is_inside(path: str | Path, base: str | Path) -> bool:
    return Path(path) == Path(base) or Path(path).is_relative_to(Path(base))


def parent_in_repo(dst: Path, repo: Path) -> bool:
    """True if dst's parent resolves into the repo, so writing dst would modify the checkout."""
    return is_inside(os.path.realpath(dst.parent), os.path.realpath(repo))


def unit_dirs(scope: str, ctx: Ctx) -> list[Path]:
    if scope == "user":
        return [ctx.home / ".config/systemd/user"]
    return [ctx.on_root("/etc/systemd/system")]


def unit_enabled(unit: str, scope: str, ctx: Ctx) -> bool:
    """Enabled means a *.wants/ or *.requires/ symlink exists, as systemctl enable creates."""
    for base in unit_dirs(scope, ctx):
        if not base.is_dir():
            continue
        for sub in base.iterdir():
            if sub.name.endswith((".wants", ".requires")) and os.path.lexists(sub / unit):
                return True
    return False


def processes(ctx: Ctx) -> set[str]:
    """argv[0] basenames from /proc/*/cmdline."""
    names = set()
    proc = ctx.on_root("/proc")
    try:
        entries = list(proc.iterdir())
    except OSError:
        return names
    for d in entries:
        if not d.name.isdigit():
            continue
        try:
            raw = (d / "cmdline").read_bytes()
        except OSError:
            continue
        argv0 = raw.split(b"\0", 1)[0].decode(errors="replace")
        if argv0:
            names.add(os.path.basename(argv0.split(" ", 1)[0]))
    return names
