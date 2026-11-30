"""Package manager adapters. Queries read the package databases directly; no processes."""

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
    def apt(self) -> set[str]:
        names: set[str] = set()
        status = self.ctx.on_root("/var/lib/dpkg/status")
        try:
            text = status.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return names
        for stanza in text.split("\n\n"):
            fields = dict(
                line.split(":", 1) for line in stanza.splitlines() if ":" in line and not line.startswith(" ")
            )
            # "want ok status": held packages ("hold ok installed") are installed too.
            if fields.get("Status", "").split()[-1:] != ["installed"]:
                continue
            names.add(fields.get("Package", "").strip().split(":")[0])
            for prov in fields.get("Provides", "").split(","):
                if prov.strip():
                    names.add(prov.strip().split(" ")[0])
        names.discard("")
        return names

    def installed(self, manager: str) -> set[str]:
        return self.apt if manager == "apt" else self.pacman

    @cached_property
    def owners(self) -> dict[str, str]:
        """Absolute path -> owning package, from pacman and dpkg file lists."""
        out: dict[str, str] = {}
        for files in self._pacman_dirs("files"):
            pkg = files.parent.name.rsplit("-", 2)[0]
            in_files = False
            for line in files.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith("%"):
                    in_files = line == "%FILES%"
                elif in_files and line and not line.endswith("/"):
                    out["/" + line] = pkg
        info = self.ctx.on_root("/var/lib/dpkg/info")
        if info.is_dir():
            for lst in info.glob("*.list"):
                pkg = lst.stem.split(":")[0]
                for line in lst.read_text(encoding="utf-8", errors="replace").splitlines():
                    out.setdefault(line, pkg)
        return out

    def owner_of(self, path: str) -> str | None:
        return self.owners.get(path)

    def _pacman_dirs(self, name: str) -> list[Path]:
        local = self.ctx.on_root("/var/lib/pacman/local")
        if not local.is_dir():
            return []
        return [d / name for d in local.iterdir() if (d / name).is_file()]


def install_argv(manager: str, tool: str, pkgs: list[str], sysupgrade: bool = False) -> list[list[str]]:
    if manager == "pacman":
        return [[tool, "-Syu" if sysupgrade else "-S", "--needed", "--noconfirm", "--", *pkgs]]
    if manager == "apt":
        return [
            [tool, "update"],
            ["env", "DEBIAN_FRONTEND=noninteractive", tool, "install", "-y", "--", *pkgs],
        ]
    if manager == "aur":
        return [[tool, "-S", "--needed", "--noconfirm", "--", *pkgs]]
    raise ValueError(manager)


def remove_argv(manager: str, tool: str, pkgs: list[str]) -> list[str]:
    if manager in ("pacman", "aur"):
        return [tool, "-Rs", "--noconfirm", "--", *pkgs]
    return ["env", "DEBIAN_FRONTEND=noninteractive", tool, "remove", "-y", "--", *pkgs]


def tool_name(manager: str, aur_helper: str) -> str:
    return {"pacman": "pacman", "apt": "apt-get", "aur": aur_helper}[manager]
