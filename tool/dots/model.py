from __future__ import annotations

import os
import shutil
from dataclasses import dataclass, field
from pathlib import Path

SCHEMA = 1
MANAGERS = ("pacman", "aur", "apt")
ROOT_MANAGERS = ("pacman", "apt")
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
class Unit:
    name: str
    scope: str = "system"
    enable: bool = True
    now: bool = False
    when: Cond = ()


@dataclass(frozen=True)
class Group:
    name: str
    when: Cond = ()


@dataclass(frozen=True)
class CheckSpec:
    check: str
    path: str | None = None
    contains: str | None = None
    mode: int | None = None
    unit: str | None = None
    scope: str = "system"
    process: str | None = None
    argv: tuple[str, ...] = ()
    command: str | None = None
    ids: tuple[str, ...] = ()


@dataclass(frozen=True)
class Check:
    name: str
    spec: CheckSpec
    severity: str = "error"
    hint: str = ""
    doc: str = ""
    when: Cond = ()


@dataclass(frozen=True)
class Replace:
    kind: str
    name: str
    contains: str | None = None
    severity: str = "error"
    hint: str = ""
    when: Cond = ()


@dataclass(frozen=True)
class Override:
    unsupported: str | None = None
    packages: dict[str, tuple[str, ...]] | None = None
    links: tuple[Link, ...] | None = None
    system_files: tuple[SystemFile, ...] | None = None
    units: tuple[Unit, ...] | None = None
    probe_values: dict[str, bool] = field(default_factory=dict)


@dataclass(frozen=True)
class Pack:
    name: str
    dir: Path
    description: str = ""
    docs: str = "README.md"
    requires: tuple[str, ...] = ()
    notes: tuple[str, ...] = ()
    packages: dict[str, tuple[str, ...]] | None = None
    links: tuple[Link, ...] = ()
    system_files: tuple[SystemFile, ...] = ()
    units: tuple[Unit, ...] = ()
    groups: tuple[Group, ...] = ()
    replaces: tuple[Replace, ...] = ()
    probes: dict[str, CheckSpec] = field(default_factory=dict)
    doctor: tuple[Check, ...] = ()
    overrides: dict[str, Override] = field(default_factory=dict)


@dataclass(frozen=True)
class Target:
    id: str
    description: str = ""
    abstract: bool = False
    inherits: str | None = None
    managers: tuple[str, ...] = ()
    aur_helper: str = "yay"
    privileged: bool = True
    default_collection: str | None = None
    expect_os: tuple[str, ...] = ()
    expect_probes: tuple[str, ...] = ()
    probe_values: dict[str, bool] = field(default_factory=dict)
    lineage: tuple[str, ...] = ()


@dataclass(frozen=True)
class Collection:
    name: str
    description: str = ""
    include: tuple[str, ...] = ()
    packs: tuple[str, ...] = ()


@dataclass(frozen=True)
class Repo:
    root: Path
    packs: dict[str, Pack]
    collections: dict[str, Collection]
    targets: dict[str, Target]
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
