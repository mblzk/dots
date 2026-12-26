from __future__ import annotations

import os
import shutil
from dataclasses import dataclass, field
from pathlib import Path

SCHEMA = 1
MANAGERS = ("pacman", "aur")
# What configs/ holds: every item has it, and a style replaces only what it has its own version of.
BASE_STYLE = "base"
CONFIGS = "configs/"
README = "README.md"
# Anything root executes is looked up here, never on the user's PATH.
SYSTEM_PATH = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin"
PRIV_TOOLS = ("sudo", "run0", "doas")

Cond = tuple[str, ...]


class DotsError(Exception):
    pass


class ManifestError(DotsError):
    pass


@dataclass(frozen=True)
class Link:
    src: str
    dst: str
    when: Cond = ()


@dataclass(frozen=True)
class SystemFile:
    src: str
    dst: str
    mode: int = 0o644
    owner: str = "root"
    group: str = "root"
    when: Cond = ()


@dataclass(frozen=True)
class SystemDir:
    """A folder whose files are copied as root, each with mode 0644."""

    src: str
    dst: str
    when: Cond = ()


@dataclass(frozen=True)
class Unit:
    name: str
    scope: str = "system"
    now: bool = False
    restart: bool = False
    when: Cond = ()


@dataclass(frozen=True)
class Group:
    name: str
    when: Cond = ()


@dataclass(frozen=True)
class Reload:
    """A command that makes a running program take up its changed config."""

    process: str
    run: tuple[str, ...]


@dataclass(frozen=True)
class CheckSpec:
    check: str
    path: str | None = None
    contains: str | None = None
    process: str | None = None
    argv: tuple[str, ...] = ()


@dataclass(frozen=True)
class Check:
    name: str
    spec: CheckSpec
    severity: str = "error"
    hint: str = ""
    doc: str = ""
    when: Cond = ()


@dataclass(frozen=True)
class Pack:
    name: str
    dir: Path
    description: str = ""
    requires: tuple[str, ...] = ()
    notes: tuple[str, ...] = ()
    packages: dict[str, tuple[str, ...]] | None = None
    links: tuple[Link, ...] = ()
    system_files: tuple[SystemFile, ...] = ()
    system_dirs: tuple[SystemDir, ...] = ()
    units: tuple[Unit, ...] = ()
    groups: tuple[Group, ...] = ()
    reloads: tuple[Reload, ...] = ()
    probes: dict[str, CheckSpec] = field(default_factory=dict)
    doctor: tuple[Check, ...] = ()


@dataclass(frozen=True)
class Target:
    id: str
    description: str = ""
    managers: tuple[str, ...] = ()
    aur_helper: str = "yay"
    default_collection: str | None = None
    style: str = BASE_STYLE
    expect_os: tuple[str, ...] = ()
    expect_probes: tuple[str, ...] = ()


@dataclass(frozen=True)
class Collection:
    name: str
    description: str = ""
    include: tuple[str, ...] = ()
    packs: tuple[str, ...] = ()


@dataclass(frozen=True)
class Style:
    """Alternatives to configs/ in styles/<name>/, plus the packages they need: pack -> manager -> names."""

    name: str
    description: str = ""
    packages: dict[str, dict[str, tuple[str, ...]]] = field(default_factory=dict)
    problem: str = ""


@dataclass(frozen=True)
class Repo:
    root: Path
    packs: dict[str, Pack]
    collections: dict[str, Collection]
    targets: dict[str, Target]
    styles: dict[str, Style]
    probes: dict[str, CheckSpec]


@dataclass(frozen=True)
class Ctx:
    """Where the tool reads manifests from and which filesystem it acts on."""

    manifest_root: Path
    repo: Path
    home: Path
    root: Path
    state_dir: Path
    bin_dir: Path | None = None
    priv: str | None = None

    @property
    def fake(self) -> bool:
        return self.root != Path("/")

    def expand(self, path: str) -> Path:
        if path.startswith("~/"):
            return self.home / path[2:]
        return self.on_root(path)

    def on_root(self, path: str) -> Path:
        return self.root / path.lstrip("/")

    def display(self, real: Path) -> str:
        """Inverse of expand(), for messages."""
        for base, prefix in ((self.home, "~/"), (self.root, "/")):
            try:
                rel = real.relative_to(base)
            except ValueError:
                continue
            return prefix + str(rel) if str(rel) != "." else prefix.rstrip("/") or "/"
        return str(real)

    def tool(self, name: str) -> str | None:
        if self.fake:
            assert self.bin_dir is not None
            cand = self.bin_dir / name
            return str(cand) if os.access(cand, os.X_OK) else None
        return shutil.which(name)

    def root_tool(self, name: str) -> str | None:
        if self.fake:
            return self.tool(name)
        return shutil.which(name, path=SYSTEM_PATH)

    def child_env(self) -> dict[str, str]:
        env = {k: v for k, v in os.environ.items() if k not in ("BASH_ENV", "ENV")}
        if self.fake:
            env["DOTS_ROOT"] = str(self.root)
            env["HOME"] = str(self.home)
        return env
