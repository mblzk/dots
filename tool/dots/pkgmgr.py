"""pacman and the AUR helper. Queries read the package database directly; no processes."""

from __future__ import annotations

import re
from functools import cached_property
from pathlib import Path

from .model import Ctx

_VERSION_SUFFIX = re.compile(r"[<>=].*$")


class PackageDb:
    """Installed packages and owned files for one root, loaded lazily."""

    def __init__(self, ctx: Ctx):
        self.ctx = ctx

    @cached_property
    def pacman(self) -> set[str]:
        names: set[str] = set()
        for desc in self._pacman_dirs("desc"):
            section = None
            for line in desc.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith("%") and line.endswith("%"):
                    section = line
                elif line and section in ("%NAME%", "%PROVIDES%"):
                    names.add(_VERSION_SUFFIX.sub("", line))
        return names

    @cached_property
    def owners(self) -> dict[str, str]:
        """Absolute path -> owning package, from pacman's file lists."""
        out: dict[str, str] = {}
        for files in self._pacman_dirs("files"):
            pkg = files.parent.name.rsplit("-", 2)[0]
            in_files = False
            for line in files.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith("%"):
                    in_files = line == "%FILES%"
                elif in_files and line and not line.endswith("/"):
                    out["/" + line] = pkg
        return out

    def owner_of(self, path: str) -> str | None:
        return self.owners.get(path)

    def _pacman_dirs(self, name: str) -> list[Path]:
        local = self.ctx.on_root("/var/lib/pacman/local")
        if not local.is_dir():
            return []
        return [d / name for d in local.iterdir() if (d / name).is_file()]


def install_argv(tool: str, pkgs: list[str], sysupgrade: bool = False) -> list[str]:
    return [tool, "-Syu" if sysupgrade else "-S", "--needed", "--noconfirm", "--", *pkgs]


def remove_argv(tool: str, pkgs: list[str]) -> list[str]:
    return [tool, "-Rs", "--noconfirm", "--", *pkgs]
