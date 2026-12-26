"""Target detection, and what each pack comes down to on this target in this style."""

from __future__ import annotations

from dataclasses import dataclass, field, replace

from .model import BASE_STYLE, DotsError, Group, Link, Pack, Repo, Style, SystemFile, Target, Unit
from .probes import Prober, os_ids
from .validate import expand_collection, expand_system_dir, styled_src


@dataclass
class Resolved:
    pack: Pack
    supported: bool
    reason: str = ""
    packages: list[tuple[str, str]] = field(default_factory=list)
    links: list[Link] = field(default_factory=list)
    system_files: list[SystemFile] = field(default_factory=list)
    units: list[Unit] = field(default_factory=list)
    groups: list[Group] = field(default_factory=list)
    gated: list[tuple[str, str]] = field(default_factory=list)
    styled: bool = False

    @property
    def name(self) -> str:
        return self.pack.name


def get_target(repo: Repo, tid: str) -> Target:
    if tid not in repo.targets:
        raise DotsError(f"unknown target {tid!r} (known: {', '.join(sorted(repo.targets))})")
    return repo.targets[tid]


def get_style(repo: Repo, name: str) -> Style:
    if name == BASE_STYLE:
        return Style(BASE_STYLE)
    if name not in repo.styles:
        raise DotsError(f"unknown style {name!r} (known: {', '.join([BASE_STYLE, *sorted(repo.styles)])}); choose one with --style")
    style = repo.styles[name]
    if style.problem:
        raise DotsError(f"style {name!r} cannot be used: {style.problem}")
    return style


def detect(repo: Repo, prober: Prober) -> Target:
    ids = set(os_ids(prober.ctx))
    matches = [t for t in repo.targets.values() if ids & set(t.expect_os) and prober.holds(t.expect_probes)]
    if len(matches) != 1:
        found = ", ".join(sorted(m.id for m in matches)) or "none"
        raise DotsError(f"cannot auto-detect the target (os ids {sorted(ids)}, matching: {found}); pass --target")
    return matches[0]


def support(pack: Pack, target: Target) -> tuple[str | None, list[tuple[str, str]]]:
    """(reason it is unsupported or None, packages as (manager, name))."""
    pkgs = pack.packages
    if pkgs and not any(m in pkgs for m in target.managers):
        have = ", ".join(sorted(pkgs))
        return f"not packaged for {target.id} (managers {', '.join(target.managers)}; pack has {have})", []
    return None, [(m, p) for m in target.managers for p in (pkgs or {}).get(m, ())]


def resolve_pack(pack: Pack, target: Target, style: Style, prober: Prober) -> Resolved:
    reason, packages = support(pack, target)
    if reason is not None:
        return Resolved(pack, False, reason)
    own = style.packages.get(pack.name, {})
    extra = [(m, p) for m in target.managers for p in own.get(m, ()) if (m, p) not in packages]
    res = Resolved(pack, True, packages=packages + extra, styled=bool(extra))
    root = prober.ctx.repo

    def holds(kind: str, name: str, when: tuple[str, ...]) -> bool:
        if prober.holds(when, pack):
            return True
        res.gated.append((f"{kind} {name}", f"when {' '.join(when)} is false"))
        return False

    def source(src: str) -> str:
        chosen = styled_src(src, style.name, root)
        res.styled |= chosen != src
        return chosen

    res.links = [replace(ln, src=source(ln.src)) for ln in pack.links if holds("link", ln.dst, ln.when)]
    res.system_files = [replace(sf, src=source(sf.src)) for sf in pack.system_files if holds("system_file", sf.dst, sf.when)]
    for sd in pack.system_dirs:
        if holds("system_dir", sd.dst, sd.when):
            res.system_files += expand_system_dir(sd, source(sd.src), root)
    res.units = [u for u in pack.units if holds("unit", u.name, u.when)]
    res.groups = [g for g in pack.groups if holds("group", g.name, g.when)]
    return res


def order_with_requires(repo: Repo, names: list[str]) -> list[str]:
    out: list[str] = []

    def visit(n: str, stack: tuple[str, ...]) -> None:
        if n in out:
            return
        if n in stack:
            raise DotsError(f"requires cycle: {' -> '.join(stack + (n,))}")
        if n not in repo.packs:
            raise DotsError(f"unknown pack {n!r}")
        for r in repo.packs[n].requires:
            visit(r, stack + (n,))
        out.append(n)

    for n in names:
        visit(n, ())
    return out


@dataclass
class Selection:
    explicit: list[str]
    via_collection: list[str]

    @property
    def names(self) -> list[str]:
        return self.explicit + [p for p in self.via_collection if p not in self.explicit]


def select(repo: Repo, packs: list[str], collections: list[str]) -> Selection:
    for c in collections:
        if c not in repo.collections:
            raise DotsError(f"unknown collection {c!r} (known: {', '.join(sorted(repo.collections))})")
    for p in packs:
        if p not in repo.packs:
            raise DotsError(f"unknown pack {p!r} (known: {', '.join(sorted(repo.packs))})")
    via: list[str] = []
    for c in collections:
        via += [p for p in expand_collection(repo, c) if p not in via]
    return Selection(list(packs), via)


def resolve_selection(repo: Repo, sel: Selection, target: Target, style: Style, prober: Prober) -> tuple[list[Resolved], list[str]]:
    """Returns supported packs in dependency order and warnings for skipped ones."""
    warnings: list[str] = []
    out: list[Resolved] = []
    for name in order_with_requires(repo, sel.names):
        res = resolve_pack(repo.packs[name], target, style, prober)
        if not res.supported:
            if name in sel.explicit:
                raise DotsError(f"pack {name!r} is {res.reason}")
            warnings.append(f"skip {name}: {res.reason}")
            continue
        missing = [r for r in res.pack.requires if r not in {o.name for o in out}]
        if missing:
            warnings.append(f"skip {name}: requires {', '.join(missing)}, which is not available on {target.id}")
            continue
        out.append(res)
    return out, warnings
