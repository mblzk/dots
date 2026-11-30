"""Load and validate the TOML manifests. Every unknown key is an error."""

from __future__ import annotations

import re
import tomllib
from pathlib import Path
from typing import Any

from .model import (
    MANAGERS,
    SCHEMA,
    Check,
    CheckSpec,
    Collection,
    Group,
    Cond,
    Link,
    ManifestError,
    Override,
    Pack,
    Replace,
    Repo,
    SystemFile,
    Target,
    Unit,
)

PATH_RE = re.compile(r"^[A-Za-z0-9._/@+~-]+$")
GLOB_RE = re.compile(r"^[A-Za-z0-9._/@+~*?\[\]-]+$")
# The spec regex, plus: no leading "-" or "." so a name can never read as an option.
PACKAGE_RE = re.compile(r"^[a-z0-9@_+][a-z0-9@._+-]*$")
UNIT_RE = re.compile(r"^[A-Za-z0-9@._-]+\.(service|timer|socket|path)$")
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]*$")
COND_RE = re.compile(r"^!?[a-z0-9][a-z0-9_-]*$")
USER_RE = re.compile(r"^[a-z_][a-z0-9_-]*$")
ENTRY_RE = re.compile(r"^[A-Za-z0-9._@+-]+\.desktop$")
MODE_RE = re.compile(r"^0?[0-7]{3,4}$")

SYSTEM_PREFIXES = ("/etc/", "/usr/local/", "/usr/share/polkit-1/actions/")
SEVERITIES = ("error", "warn", "info")
REPLACE_KINDS = ("xdg_autostart", "user_unit", "system_unit", "package", "config_line")
PROBE_CHECKS = {
    "glob_exists": ("path",),
    "path_exists": ("path",),
    "file_contains": ("path", "contains"),
    "command_exists": ("command",),
    "os_id": ("ids",),
    "systemd_running": (),
}
DOCTOR_CHECKS = {
    **PROBE_CHECKS,
    "file_mode": ("path", "mode"),
    "path_secure": ("path",),
    "file_absent": ("path",),
    "file_not_contains": ("path", "contains"),
    "unit_enabled": ("unit",),
    "unit_active": ("unit",),
    "process_running": ("process",),
    "process_absent": ("process",),
    "command": ("argv",),
}
_MISSING = object()


class Fields:
    """Typed access to one TOML table that remembers which keys were read."""

    def __init__(self, data: Any, where: str):
        if not isinstance(data, dict):
            raise ManifestError(f"{where}: expected a table")
        self.data = data
        self.where = where
        self.used: set[str] = set()

    def err(self, key: str, msg: str) -> ManifestError:
        return ManifestError(f"{self.where}: {key}: {msg}")

    def raw(self, key: str, default: Any = _MISSING) -> Any:
        self.used.add(key)
        if key in self.data:
            return self.data[key]
        if default is _MISSING:
            raise self.err(key, "required key missing")
        return default

    def str(self, key: str, default: Any = _MISSING, pattern: re.Pattern[str] | None = None) -> Any:
        if key not in self.data and default is not _MISSING:
            self.used.add(key)
            return default
        val = self.raw(key)
        if not isinstance(val, str):
            raise self.err(key, "expected a string")
        if pattern is not None and not pattern.fullmatch(val):
            raise self.err(key, f"invalid value {val!r}")
        return val

    def bool(self, key: str, default: bool) -> bool:
        val = self.raw(key, default)
        if not isinstance(val, bool):
            raise self.err(key, "expected true or false")
        return val

    def strlist(self, key: str, pattern: re.Pattern[str] | None = None) -> tuple[str, ...]:
        val = self.raw(key, [])
        if not isinstance(val, list) or not all(isinstance(v, str) for v in val):
            raise self.err(key, "expected a list of strings")
        for v in val:
            if pattern is not None and not pattern.fullmatch(v):
                raise self.err(key, f"invalid value {v!r}")
        if len(set(val)) != len(val):
            raise self.err(key, "duplicate entries")
        return tuple(val)

    def tables(self, key: str) -> list[Fields]:
        val = self.raw(key, [])
        if not isinstance(val, list):
            raise self.err(key, "expected an array of tables ([[...]])")
        return [Fields(v, f"{self.where}: {key}[{i}]") for i, v in enumerate(val)]

    def table(self, key: str) -> Fields | None:
        val = self.raw(key, None)
        return None if val is None else Fields(val, f"{self.where}: {key}")

    def when(self) -> Cond:
        return self.strlist("when", COND_RE)

    def done(self) -> None:
        unknown = sorted(set(self.data) - self.used)
        if unknown:
            raise ManifestError(f"{self.where}: unknown key(s): {', '.join(unknown)}")


def read_toml(path: Path) -> dict[str, Any]:
    try:
        with path.open("rb") as fh:
            return tomllib.load(fh)
    except tomllib.TOMLDecodeError as exc:
        raise ManifestError(f"{path}: {exc}") from None
    except OSError as exc:
        raise ManifestError(f"{path}: {exc.strerror}") from None


def path_problem(value: str, *, glob: bool = False) -> str | None:
    if not (GLOB_RE if glob else PATH_RE).fullmatch(value):
        return f"invalid path {value!r} (allowed: {PATH_RE.pattern})"
    parts = value.split("/")
    if ".." in parts or "." in parts[1:] or "" in parts[1:-1] or value.endswith("/") and value != "/":
        return f"path {value!r} must be normalised (no '.', '..', '//', trailing '/')"
    if "~" in value[1:] or (value.startswith("~") and not value.startswith("~/")):
        return "'~/' is only allowed as a prefix"
    return None


def check_path(f: Fields, key: str, value: str, *, glob: bool = False) -> str:
    problem = path_problem(value, glob=glob)
    if problem:
        raise f.err(key, problem)
    return value


def check_src(f: Fields, key: str, value: str, repo_root: Path) -> str:
    check_path(f, key, value)
    if value.startswith(("/", "~")):
        raise f.err(key, f"src {value!r} must be relative to the repo")
    full = (repo_root / value).resolve()
    if not full.is_relative_to(repo_root.resolve()):
        raise f.err(key, f"src {value!r} leaves the repo")
    if not full.exists():
        raise f.err(key, f"src {value!r} does not exist in {repo_root}")
    return value


def check_abs_or_home(f: Fields, key: str, value: str, *, glob: bool = False) -> str:
    check_path(f, key, value, glob=glob)
    if not value.startswith(("/", "~/")):
        raise f.err(key, f"{value!r} must start with '/' or '~/'")
    return value


def parse_mode(f: Fields, key: str, default: Any = _MISSING) -> int | None:
    val = f.str(key, default)
    if val is None:
        return None
    if not MODE_RE.fullmatch(val):
        raise f.err(key, f"mode must be an octal string like \"0644\", got {val!r}")
    return int(val, 8)


def parse_spec(f: Fields, kinds: dict[str, tuple[str, ...]]) -> CheckSpec:
    kind = f.str("check")
    if kind not in kinds:
        raise f.err("check", f"unknown check {kind!r} (one of: {', '.join(kinds)})")
    need = kinds[kind]
    present = {k for k in ("path", "contains", "mode", "unit", "process", "argv", "command", "ids") if k in f.data}
    extra = present - set(need)
    if extra:
        raise f.err(", ".join(sorted(extra)), f"not used by check {kind!r}")
    path = None
    if "path" in need:
        path = check_abs_or_home(f, "path", f.str("path"), glob=kind == "glob_exists")
    contains = f.str("contains") if "contains" in need else None
    mode = parse_mode(f, "mode") if "mode" in need else None
    unit = f.str("unit", pattern=UNIT_RE) if "unit" in need else None
    scope = "system"
    if "unit" in need:
        scope = f.str("scope", "system")
        if scope not in ("system", "user"):
            raise f.err("scope", "must be 'system' or 'user'")
    process = f.str("process", pattern=re.compile(r"^[A-Za-z0-9._@+-]+$")) if "process" in need else None
    argv: tuple[str, ...] = ()
    if "argv" in need:
        argv = f.strlist("argv")
        if not argv:
            raise f.err("argv", "must not be empty")
    command = f.str("command", pattern=re.compile(r"^[A-Za-z0-9._@+-]+$")) if "command" in need else None
    ids = f.strlist("ids", NAME_RE) if "ids" in need else ()
    if "ids" in need and not ids:
        raise f.err("ids", "must not be empty")
    return CheckSpec(kind, path, contains, mode, unit, scope, process, argv, command, ids)


def parse_probes(f: Fields | None) -> dict[str, CheckSpec]:
    out: dict[str, CheckSpec] = {}
    if f is None:
        return out
    for name in list(f.data):
        if not NAME_RE.fullmatch(name):
            raise f.err(name, "invalid probe name")
        sub = Fields(f.raw(name), f"{f.where}.{name}")
        out[name] = parse_spec(sub, PROBE_CHECKS)
        sub.done()
    return out


def parse_packages(f: Fields | None) -> dict[str, tuple[str, ...]] | None:
    if f is None:
        return None
    out: dict[str, tuple[str, ...]] = {}
    for mgr in list(f.data):
        if mgr not in MANAGERS:
            raise f.err(mgr, f"unknown package manager (one of: {', '.join(MANAGERS)})")
        out[mgr] = f.strlist(mgr, PACKAGE_RE)
    return out


def parse_links(fs: list[Fields], repo_root: Path) -> tuple[Link, ...]:
    out = []
    for f in fs:
        src = check_src(f, "src", f.str("src"), repo_root)
        dst = check_path(f, "dst", f.str("dst"))
        if not dst.startswith("~/") or dst == "~/":
            raise f.err("dst", "link dst must be below '~/'")
        out.append(Link(src, dst, f.when()))
        f.done()
    return tuple(out)


def parse_system_files(fs: list[Fields], repo_root: Path) -> tuple[SystemFile, ...]:
    out = []
    for f in fs:
        src = check_src(f, "src", f.str("src"), repo_root)
        if (repo_root / src).is_symlink() or not (repo_root / src).is_file():
            raise f.err("src", "system_file src must be a regular file, not a symlink")
        dst = check_path(f, "dst", f.str("dst"))
        if not dst.startswith(SYSTEM_PREFIXES) or dst.endswith("/"):
            raise f.err("dst", f"dst must be a file below one of {', '.join(SYSTEM_PREFIXES)}")
        mode = parse_mode(f, "mode", "0644")
        assert mode is not None
        if mode & 0o7022:
            raise f.err("mode", "setuid/setgid/sticky and group/other-writable modes are refused")
        owner = f.str("owner", "root", USER_RE)
        group = f.str("group", "root", USER_RE)
        out.append(SystemFile(src, dst, mode, owner, group, f.when()))
        f.done()
    return tuple(out)


def parse_units(fs: list[Fields]) -> tuple[Unit, ...]:
    out = []
    for f in fs:
        name = f.str("name", pattern=UNIT_RE)
        scope = f.str("scope", "system")
        if scope not in ("system", "user"):
            raise f.err("scope", "must be 'system' or 'user'")
        enable = f.bool("enable", True)
        now = f.bool("now", False)
        out.append(Unit(name, scope, enable, now, f.when()))
        f.done()
    return tuple(out)


def parse_groups(fs: list[Fields]) -> tuple[Group, ...]:
    out = []
    for f in fs:
        out.append(Group(f.str("name", pattern=USER_RE), f.when()))
        f.done()
    if len({g.name for g in out}) != len(out):
        raise ManifestError(f"{fs[0].where}: duplicate group")
    return tuple(out)


def parse_replaces(fs: list[Fields]) -> tuple[Replace, ...]:
    out = []
    for f in fs:
        kind = f.str("kind")
        if kind not in REPLACE_KINDS:
            raise f.err("kind", f"unknown kind {kind!r} (one of: {', '.join(REPLACE_KINDS)})")
        contains = None
        if kind == "xdg_autostart":
            name = f.str("entry", pattern=ENTRY_RE)
        elif kind in ("user_unit", "system_unit"):
            name = f.str("unit", pattern=UNIT_RE)
        elif kind == "package":
            name = f.str("package", pattern=PACKAGE_RE)
        else:
            name = check_abs_or_home(f, "file", f.str("file"))
            contains = f.str("contains")
            if not contains:
                raise f.err("contains", "must not be empty")
        severity = f.str("severity", "error" if kind == "config_line" else "warn")
        if severity not in SEVERITIES:
            raise f.err("severity", f"one of {', '.join(SEVERITIES)}")
        out.append(Replace(kind, name, contains, severity, f.str("hint", ""), f.when()))
        f.done()
    return tuple(out)


def parse_doctor(fs: list[Fields]) -> tuple[Check, ...]:
    out = []
    names: set[str] = set()
    for f in fs:
        name = f.str("name")
        if name in names:
            raise f.err("name", f"duplicate doctor check {name!r}")
        names.add(name)
        spec = parse_spec(f, DOCTOR_CHECKS)
        severity = f.str("severity", "error")
        if severity not in SEVERITIES:
            raise f.err("severity", f"one of {', '.join(SEVERITIES)}")
        out.append(Check(name, spec, severity, f.str("hint", ""), f.str("doc", ""), f.when()))
        f.done()
    return tuple(out)


def parse_probe_values(f: Fields | None) -> dict[str, bool]:
    if f is None:
        return {}
    out = {}
    for k in list(f.data):
        if not NAME_RE.fullmatch(k):
            raise f.err(k, "invalid probe name")
        out[k] = f.bool(k, False)
    return out


def parse_override(f: Fields, repo_root: Path) -> Override:
    unsupported = f.raw("unsupported", None)
    if unsupported is True:
        unsupported = "marked unsupported"
    elif unsupported is False:
        unsupported = None
    elif unsupported is not None and not isinstance(unsupported, str):
        raise f.err("unsupported", "expected true or a reason string")
    ov = Override(
        unsupported=unsupported,
        packages=parse_packages(f.table("packages")),
        links=parse_links(f.tables("link"), repo_root) if "link" in f.data else None,
        system_files=parse_system_files(f.tables("system_file"), repo_root) if "system_file" in f.data else None,
        units=parse_units(f.tables("unit")) if "unit" in f.data else None,
        probe_values=parse_probe_values(f.table("probe_values")),
    )
    f.done()
    return ov


def load_pack(pack_dir: Path, repo_root: Path) -> Pack:
    f = Fields(read_toml(pack_dir / "pack.toml"), str((pack_dir / "pack.toml").relative_to(repo_root)))
    schema = f.raw("schema")
    if schema != SCHEMA:
        raise f.err("schema", f"unsupported schema {schema!r} (this tool reads schema {SCHEMA})")
    name = f.str("name", pattern=NAME_RE)
    if name != pack_dir.name:
        raise f.err("name", f"must match the directory name {pack_dir.name!r}")
    docs = check_path(f, "docs", f.str("docs", "README.md"))
    notes_raw = f.raw("notes", [])
    notes = (notes_raw,) if isinstance(notes_raw, str) else None
    if notes is None:
        notes = f.strlist("notes")
    overrides: dict[str, Override] = {}
    target_tbl = f.table("target")
    if target_tbl is not None:
        for tid in list(target_tbl.data):
            if not NAME_RE.fullmatch(tid):
                raise target_tbl.err(tid, "invalid target id")
            overrides[tid] = parse_override(Fields(target_tbl.raw(tid), f"{f.where}: target.{tid}"), repo_root)
    pack = Pack(
        name=name,
        dir=pack_dir,
        description=f.str("description", ""),
        docs=docs,
        requires=f.strlist("requires", NAME_RE),
        notes=notes,
        packages=parse_packages(f.table("packages")),
        links=parse_links(f.tables("link"), repo_root),
        system_files=parse_system_files(f.tables("system_file"), repo_root),
        units=parse_units(f.tables("unit")),
        groups=parse_groups(f.tables("group")),
        replaces=parse_replaces(f.tables("replaces")),
        probes=parse_probes(f.table("probes")),
        doctor=parse_doctor(f.tables("doctor")),
        overrides=overrides,
    )
    f.done()
    if not (pack_dir / docs).is_file():
        raise ManifestError(f"{f.where}: docs file {docs!r} is missing")
    return pack


def load_collections(path: Path) -> dict[str, Collection]:
    if not path.exists():
        return {}
    top = Fields(read_toml(path), path.name)
    out: dict[str, Collection] = {}
    tbl = top.table("collections")
    top.done()
    if tbl is None:
        return out
    for name in list(tbl.data):
        if not NAME_RE.fullmatch(name):
            raise tbl.err(name, "invalid collection name")
        f = Fields(tbl.raw(name), f"{path.name}: collections.{name}")
        out[name] = Collection(name, f.str("description", ""), f.strlist("include", NAME_RE), f.strlist("packs", NAME_RE))
        f.done()
    return out


def load_global_probes(path: Path) -> dict[str, CheckSpec]:
    if not path.exists():
        return {}
    top = Fields(read_toml(path), path.name)
    probes = parse_probes(top.table("probes"))
    top.done()
    return probes


def load_raw_target(path: Path) -> tuple[Target, set[str]]:
    f = Fields(read_toml(path), f"targets/{path.name}")
    tid = f.str("id", pattern=NAME_RE)
    if tid != path.stem:
        raise f.err("id", f"must match the file name {path.stem!r}")
    managers = f.strlist("managers")
    for m in managers:
        if m not in MANAGERS:
            raise f.err("managers", f"unknown manager {m!r}")
    expect = f.table("expect")
    expect_os: tuple[str, ...] = ()
    expect_probes: tuple[str, ...] = ()
    if expect is not None:
        expect_os = expect.strlist("os_id", NAME_RE)
        expect_probes = expect.strlist("probes", COND_RE)
        expect.done()
    t = Target(
        id=tid,
        description=f.str("description", ""),
        abstract=f.bool("abstract", False),
        inherits=f.str("inherits", None, NAME_RE),
        managers=managers,
        aur_helper=f.str("aur_helper", "yay", re.compile(r"^[A-Za-z0-9._-]+$")),
        privileged=f.bool("privileged", True),
        default_collection=f.str("default_collection", None, NAME_RE),
        expect_os=expect_os,
        expect_probes=expect_probes,
        probe_values=parse_probe_values(f.table("probe_values")),
    )
    present = set(f.data)
    f.done()
    return t, present


def resolve_targets(raw: dict[str, tuple[Target, set[str]]]) -> dict[str, Target]:
    """Merge each target with its parent chain; child keys win, probe_values merge."""
    out: dict[str, Target] = {}

    def resolve(tid: str, seen: tuple[str, ...]) -> Target:
        if tid in out:
            return out[tid]
        if tid in seen:
            raise ManifestError(f"targets: inheritance cycle {' -> '.join(seen + (tid,))}")
        if tid not in raw:
            raise ManifestError(f"targets/{seen[-1]}.toml: inherits unknown target {tid!r}")
        t, present = raw[tid]
        if t.inherits is None:
            merged = t
            lineage = (tid,)
        else:
            parent = resolve(t.inherits, seen + (tid,))
            vals = {}
            for key in ("description", "managers", "aur_helper", "privileged", "default_collection"):
                vals[key] = getattr(t, key) if key in present else getattr(parent, key)
            merged = Target(
                id=tid,
                abstract=t.abstract,
                inherits=t.inherits,
                expect_os=t.expect_os,
                expect_probes=t.expect_probes,
                probe_values={**parent.probe_values, **t.probe_values},
                **vals,
            )
            lineage = (tid,) + parent.lineage
        merged = Target(**{**merged.__dict__, "lineage": lineage})
        if not merged.abstract and not merged.managers:
            raise ManifestError(f"targets/{tid}.toml: a concrete target needs managers")
        out[tid] = merged
        return merged

    for tid in raw:
        resolve(tid, ())
    return out


def load_repo(root: Path) -> Repo:
    root = root.resolve()
    packs: dict[str, Pack] = {}
    packs_dir = root / "packs"
    if packs_dir.is_dir():
        for d in sorted(packs_dir.iterdir()):
            if d.is_dir() and (d / "pack.toml").exists():
                packs[d.name] = load_pack(d, root)
    targets_dir = root / "targets"
    raw = {p.stem: load_raw_target(p) for p in sorted(targets_dir.glob("*.toml"))} if targets_dir.is_dir() else {}
    repo = Repo(
        root=root,
        packs=packs,
        collections=load_collections(root / "collections.toml"),
        targets=resolve_targets(raw),
        probes=load_global_probes(root / "probes.toml"),
    )
    check_references(repo)
    return repo


def check_references(repo: Repo) -> None:
    errors: list[str] = []
    all_probe_names = set(repo.probes)
    for pack in repo.packs.values():
        for name in pack.probes:
            if name in repo.probes:
                errors.append(f"packs/{pack.name}: probe {name!r} shadows a global probe")
        all_probe_names |= set(pack.probes)
    for pack in repo.packs.values():
        known = set(repo.probes) | set(pack.probes)
        where = f"packs/{pack.name}/pack.toml"
        for req in pack.requires:
            if req not in repo.packs:
                errors.append(f"{where}: requires unknown pack {req!r}")
        conds: list[str] = []
        items: list[Any] = [*pack.links, *pack.system_files, *pack.units, *pack.groups, *pack.replaces, *pack.doctor]
        for ov_id, ov in pack.overrides.items():
            if ov_id not in repo.targets:
                errors.append(f"{where}: target.{ov_id}: unknown target")
            items += [*(ov.links or ()), *(ov.system_files or ()), *(ov.units or ())]
            for k in ov.probe_values:
                if k not in known:
                    errors.append(f"{where}: target.{ov_id}.probe_values: unknown probe {k!r}")
        for it in items:
            conds += it.when
        for c in conds:
            if c.lstrip("!") not in known:
                errors.append(f"{where}: when: unknown probe {c.lstrip('!')!r}")
        for label, dsts in (
            ("link dst", [ln.dst for ln in pack.links]),
            ("system_file dst", [s.dst for s in pack.system_files]),
        ):
            dup = {d for d in dsts if dsts.count(d) > 1}
            if dup:
                errors.append(f"{where}: duplicate {label}: {', '.join(sorted(dup))}")
    owners: dict[str, str] = {}
    for pack in repo.packs.values():
        dsts = {ln.dst for ln in pack.links} | {s.dst for s in pack.system_files}
        for ov in pack.overrides.values():
            dsts |= {ln.dst for ln in ov.links or ()} | {s.dst for s in ov.system_files or ()}
        for d in sorted(dsts):
            if d in owners:
                errors.append(f"dst {d} is declared by both {owners[d]!r} and {pack.name!r}")
            owners.setdefault(d, pack.name)
    for c in repo.collections.values():
        for p in c.packs:
            if p not in repo.packs:
                errors.append(f"collections.toml: {c.name}: unknown pack {p!r}")
        for inc in c.include:
            if inc not in repo.collections:
                errors.append(f"collections.toml: {c.name}: includes unknown collection {inc!r}")
    for t in repo.targets.values():
        if t.default_collection and t.default_collection not in repo.collections:
            errors.append(f"targets/{t.id}.toml: unknown default_collection {t.default_collection!r}")
        for p in t.expect_probes:
            if p.lstrip("!") not in repo.probes:
                errors.append(f"targets/{t.id}.toml: expect.probes: unknown global probe {p.lstrip('!')!r}")
        for k in t.probe_values:
            if k not in all_probe_names:
                errors.append(f"targets/{t.id}.toml: probe_values: unknown probe {k!r}")
    if errors:
        raise ManifestError("\n".join(errors))
    for c in repo.collections:
        expand_collection(repo, c)


def expand_collection(repo: Repo, name: str, seen: tuple[str, ...] = ()) -> list[str]:
    if name in seen:
        raise ManifestError(f"collections.toml: include cycle {' -> '.join(seen + (name,))}")
    coll = repo.collections[name]
    out: list[str] = []
    for inc in coll.include:
        out += [p for p in expand_collection(repo, inc, seen + (name,)) if p not in out]
    out += [p for p in coll.packs if p not in out]
    return out
