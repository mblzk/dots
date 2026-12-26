"""Load and validate the TOML manifests. Every unknown key is an error."""

from __future__ import annotations

import os
import re
import tomllib
from pathlib import Path
from typing import Any

from .model import (
    BASE_STYLE,
    CONFIGS,
    MANAGERS,
    README,
    SCHEMA,
    Check,
    CheckSpec,
    Collection,
    Cond,
    Group,
    Link,
    ManifestError,
    Pack,
    Reload,
    Repo,
    Style,
    SystemDir,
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
PROCESS_RE = re.compile(r"^[A-Za-z0-9._@+-]+$")
MODE_RE = re.compile(r"^0?[0-7]{3,4}$")

SYSTEM_PREFIXES = ("/etc/", "/usr/local/", "/usr/share/polkit-1/actions/")
SEVERITIES = ("error", "warn", "info")
PROBE_CHECKS = {
    "glob_exists": ("path",),
    "file_contains": ("path", "contains"),
}
DOCTOR_CHECKS = {
    **PROBE_CHECKS,
    "file_not_contains": ("path", "contains"),
    "process_running": ("process",),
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
    except UnicodeDecodeError:
        raise ManifestError(f"{path}: not UTF-8") from None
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
    present = {k for k in ("path", "contains", "process", "argv") if k in f.data}
    extra = present - set(need)
    if extra:
        raise f.err(", ".join(sorted(extra)), f"not used by check {kind!r}")
    path = None
    if "path" in need:
        path = check_abs_or_home(f, "path", f.str("path"), glob=kind == "glob_exists")
    contains = f.str("contains") if "contains" in need else None
    process = f.str("process", pattern=PROCESS_RE) if "process" in need else None
    argv = parse_argv(f, "argv") if "argv" in need else ()
    return CheckSpec(kind, path, contains, process, argv)


def parse_argv(f: Fields, key: str) -> tuple[str, ...]:
    val = f.raw(key)
    if not isinstance(val, list) or not val or not all(isinstance(v, str) for v in val):
        raise f.err(key, "expected a list of strings that is not empty")
    return tuple(val)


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


def parse_system_dirs(fs: list[Fields], repo_root: Path) -> tuple[SystemDir, ...]:
    out = []
    for f in fs:
        src = check_src(f, "src", f.str("src"), repo_root)
        dst = check_path(f, "dst", f.str("dst"))
        if not dst.startswith(SYSTEM_PREFIXES) or dst.endswith("/"):
            raise f.err("dst", f"dst must be a folder below one of {', '.join(SYSTEM_PREFIXES)}")
        if not (repo_root / src).is_dir():
            raise f.err("src", "must be a folder")
        out.append(SystemDir(src, dst, f.when()))
        f.done()
    return tuple(out)


def expand_system_dir(sd: SystemDir, src: str, root: Path) -> list[SystemFile]:
    """One system file per file in src. Symlinks are followed inside the repo, so folders can share files.
    They become readable for everyone, so anything hidden (.env, .git, an editor's swap file) is refused."""
    root = root.resolve()
    out: list[SystemFile] = []

    def walk(path: Path, dst: str, stack: tuple[Path, ...]) -> None:
        real = path.resolve()
        shown = path.relative_to(root)
        if not real.is_relative_to(root):
            raise ManifestError(f"{shown}: leaves the repo")
        if real in stack:
            raise ManifestError(f"{shown}: symlink cycle")
        rel = str(real.relative_to(root))
        problem = path_problem(dst) or path_problem(rel)
        if problem or any(part.startswith(".") for part in (path.name, *rel.split("/"))):
            raise ManifestError(f"{str(shown)!r}: {problem or 'hidden files are not installed; move it out of the folder'}")
        if real.is_dir():
            for child in sorted(real.iterdir()):
                walk(child, f"{dst}/{child.name}", stack + (real,))
        elif real.is_file():
            out.append(SystemFile(rel, dst))
        else:
            raise ManifestError(f"{shown}: not a file or folder")

    if not (root / src).is_dir():
        raise ManifestError(f"{src}: must be a folder in {root}")
    walk(root / src, sd.dst, ())
    if not out:
        raise ManifestError(f"{src}: has no files to install")
    return out


def parse_units(fs: list[Fields]) -> tuple[Unit, ...]:
    out = []
    for f in fs:
        name = f.str("name", pattern=UNIT_RE)
        scope = f.str("scope", "system")
        if scope not in ("system", "user"):
            raise f.err("scope", "must be 'system' or 'user'")
        restart = f.bool("restart", False)
        if restart and scope != "user":
            raise f.err("restart", "only for user units; dots never restarts system services")
        out.append(Unit(name, scope, f.bool("now", False), restart, f.when()))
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


def parse_reloads(fs: list[Fields]) -> tuple[Reload, ...]:
    out = []
    for f in fs:
        out.append(Reload(f.str("process", pattern=PROCESS_RE), parse_argv(f, "run")))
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


def load_pack(pack_dir: Path, repo_root: Path) -> Pack:
    f = Fields(read_toml(pack_dir / "pack.toml"), str((pack_dir / "pack.toml").relative_to(repo_root)))
    schema = f.raw("schema")
    if schema != SCHEMA:
        raise f.err("schema", f"unsupported schema {schema!r} (this tool reads schema {SCHEMA})")
    name = f.str("name", pattern=NAME_RE)
    if name != pack_dir.name:
        raise f.err("name", f"must match the directory name {pack_dir.name!r}")
    notes_raw = f.raw("notes", [])
    notes = (notes_raw,) if isinstance(notes_raw, str) else None
    if notes is None:
        notes = f.strlist("notes")
    pack = Pack(
        name=name,
        dir=pack_dir,
        description=f.str("description", ""),
        requires=f.strlist("requires", NAME_RE),
        notes=notes,
        packages=parse_packages(f.table("packages")),
        links=parse_links(f.tables("link"), repo_root),
        system_files=parse_system_files(f.tables("system_file"), repo_root),
        system_dirs=parse_system_dirs(f.tables("system_dir"), repo_root),
        units=parse_units(f.tables("unit")),
        groups=parse_groups(f.tables("group")),
        reloads=parse_reloads(f.tables("reload")),
        probes=parse_probes(f.table("probes")),
        doctor=parse_doctor(f.tables("doctor")),
    )
    f.done()
    if not (pack_dir / README).is_file():
        raise ManifestError(f"{f.where}: {README} is missing")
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


def load_target(path: Path) -> Target:
    f = Fields(read_toml(path), f"targets/{path.name}")
    tid = f.str("id", pattern=NAME_RE)
    if tid != path.stem:
        raise f.err("id", f"must match the file name {path.stem!r}")
    managers = f.strlist("managers")
    if not managers or not set(managers) <= set(MANAGERS):
        raise f.err("managers", f"expected at least one of {', '.join(MANAGERS)}")
    expect = f.table("expect")
    t = Target(
        id=tid,
        description=f.str("description", ""),
        managers=managers,
        aur_helper=f.str("aur_helper", "yay", re.compile(r"^[A-Za-z0-9._-]+$")),
        default_collection=f.str("default_collection", None, NAME_RE),
        style=f.str("style", BASE_STYLE, NAME_RE),
        expect_os=expect.strlist("os_id", NAME_RE) if expect else (),
        expect_probes=expect.strlist("probes", COND_RE) if expect else (),
    )
    if expect:
        expect.done()
    f.done()
    return t


def load_styles(styles_dir: Path, repo_root: Path, packs: dict[str, Pack]) -> dict[str, Style]:
    """A broken style is loaded with its problem, so it only blocks its own use and never the way back to base."""
    if (styles_dir / BASE_STYLE).exists():
        raise ManifestError(f"styles/{BASE_STYLE}: invalid style name, {BASE_STYLE!r} is what {CONFIGS} holds")
    out: dict[str, Style] = {}
    for d in sorted(styles_dir.iterdir()) if styles_dir.is_dir() else ():
        if d.is_dir():
            try:
                out[d.name] = parse_style(d, repo_root, packs)
            except ManifestError as exc:
                out[d.name] = Style(d.name, problem=str(exc))
    return out


def parse_style(style_dir: Path, repo_root: Path, packs: dict[str, Pack]) -> Style:
    where = f"styles/{style_dir.name}"
    if not NAME_RE.fullmatch(style_dir.name):
        raise ManifestError(f"{where}: invalid style name")
    if not style_dir.resolve().is_relative_to(repo_root):
        raise ManifestError(f"{where}: leaves the repo")
    f = Fields(read_toml(style_dir / "style.toml"), f"{where}/style.toml")
    description = f.str("description", "")
    packages = {}
    table = f.table("packages")
    for pack in list(table.data) if table else ():
        if pack not in packs:
            raise table.err(pack, "unknown pack")
        packages[pack] = parse_packages(table.table(pack)) or {}
    f.done()
    for dirpath, dirnames, filenames in os.walk(style_dir):
        for path in (Path(dirpath) / n for n in [*dirnames, *filenames]):
            if not path.is_symlink():
                continue
            shown = path.relative_to(repo_root)
            if not path.exists():
                raise ManifestError(f"{shown}: dangling symlink -> {os.readlink(path)}")
            if not path.resolve().is_relative_to(repo_root):
                raise ManifestError(f"{shown}: leaves the repo")
    for sd in (sd for pack in packs.values() for sd in pack.system_dirs):
        own = expand_system_dir(sd, styled_src(sd.src, style_dir.name, repo_root), repo_root)
        clash = file_and_folder(own, expand_system_dir(sd, sd.src, repo_root))
        if clash:
            raise ManifestError(f"{where}: {clash} is a file in one of this style and {BASE_STYLE!r} and a folder in the other")
    return Style(style_dir.name, description, packages)


def file_and_folder(a: list[SystemFile], b: list[SystemFile]) -> str | None:
    """A path that is a file in one and a folder in the other: switching could not replace it."""
    for files, others in ((a, b), (b, a)):
        folders = {str(p) for f in others for p in Path(f.dst).parents}
        for f in files:
            if f.dst in folders:
                return f.dst
    return None


def styled_src(src: str, style: str, root: Path) -> str:
    """The style's own version of a config, or src itself if the style has none."""
    if style != BASE_STYLE and src.startswith(CONFIGS):
        own = f"styles/{style}/{src[len(CONFIGS):]}"
        if os.path.lexists(root / own):
            return own
    return src


def unused_in_style(repo: Repo, style: str) -> list[str]:
    """Folders of a style that replace nothing: most likely a typo."""
    base = repo.root / "styles" / style
    used = set()
    for pack in repo.packs.values():
        for item in (*pack.links, *pack.system_files, *pack.system_dirs):
            own = styled_src(item.src, style, repo.root)
            if own != item.src:
                used.add(own.split("/")[2])
    return [f"styles/{style}/{d.name} replaces no pack's config" for d in sorted(base.iterdir()) if d.is_dir() and d.name not in used]


def load_repo(root: Path) -> Repo:
    root = root.resolve()
    packs: dict[str, Pack] = {}
    packs_dir = root / "packs"
    if packs_dir.is_dir():
        for d in sorted(packs_dir.iterdir()):
            if d.is_dir() and (d / "pack.toml").exists():
                packs[d.name] = load_pack(d, root)
    targets_dir = root / "targets"
    repo = Repo(
        root=root,
        packs=packs,
        collections=load_collections(root / "collections.toml"),
        targets={p.stem: load_target(p) for p in sorted(targets_dir.glob("*.toml"))},
        styles=load_styles(root / "styles", root, packs),
        probes=load_global_probes(root / "probes.toml"),
    )
    check_references(repo)
    return repo


def check_references(repo: Repo) -> None:
    errors: list[str] = []
    for pack in repo.packs.values():
        for name in pack.probes:
            if name in repo.probes:
                errors.append(f"packs/{pack.name}: probe {name!r} shadows a global probe")
    for pack in repo.packs.values():
        known = set(repo.probes) | set(pack.probes)
        where = f"packs/{pack.name}/pack.toml"
        for req in pack.requires:
            if req not in repo.packs:
                errors.append(f"{where}: requires unknown pack {req!r}")
        conds: list[str] = []
        items: list[Any] = [*pack.links, *pack.system_files, *pack.system_dirs, *pack.units, *pack.groups, *pack.doctor]
        for it in items:
            conds += it.when
        for c in conds:
            if c.lstrip("!") not in known:
                errors.append(f"{where}: when: unknown probe {c.lstrip('!')!r}")
        for label, dsts in (
            ("link dst", [ln.dst for ln in pack.links]),
            ("system dst", [s.dst for s in (*pack.system_files, *pack.system_dirs)]),
        ):
            dup = {d for d in dsts if dsts.count(d) > 1}
            if dup:
                errors.append(f"{where}: duplicate {label}: {', '.join(sorted(dup))}")
    owners: dict[str, str] = {}
    for pack in repo.packs.values():
        dsts = {i.dst for i in (*pack.links, *pack.system_files, *pack.system_dirs)}
        for d in sorted(dsts):
            if d in owners:
                errors.append(f"dst {d} is declared by both {owners[d]!r} and {pack.name!r}")
            owners.setdefault(d, pack.name)
    for sd in (sd for pack in repo.packs.values() for sd in pack.system_dirs):
        errors += [f"dst {d} is inside the system_dir {sd.dst}" for d in sorted(owners) if d.startswith(sd.dst + "/")]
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
