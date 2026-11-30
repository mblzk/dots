"""Target detection and per-target resolution of packs."""

from __future__ import annotations

from dataclasses import dataclass, field

from .model import DotsError, Group, Link, Override, Pack, Replace, Repo, SystemFile, Target, Unit
from .probes import Prober, os_ids
from .validate import expand_collection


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
    replaces: list[Replace] = field(default_factory=list)
    gated: list[tuple[str, str]] = field(default_factory=list)
    override: Override | None = None

    @property
    def name(self) -> str:
        return self.pack.name

    def probe_overrides(self) -> dict[str, bool]:
        return self.override.probe_values if self.override else {}


def get_target(repo: Repo, tid: str) -> Target:
    if tid not in repo.targets:
        raise DotsError(f"unknown target {tid!r} (known: {', '.join(sorted(repo.targets))})")
    t = repo.targets[tid]
    if t.abstract:
        raise DotsError(f"target {tid!r} is abstract; pick one that inherits it")
    return t


def detect(repo: Repo, prober: Prober) -> Target:
    ids = set(os_ids(prober.ctx))
    matches = []
    for t in repo.targets.values():
        if t.abstract or not t.expect_os:
            continue
        if not ids & set(t.expect_os):
            continue
        # Real probe results only: probe_values pins describe the target, they must not fake a match.
        if prober.holds(t.expect_probes, None):
            matches.append(t)
    if len(matches) != 1:
        found = ", ".join(sorted(m.id for m in matches)) or "none"
        raise DotsError(f"cannot auto-detect the target (os ids {sorted(ids)}, matching: {found}); pass --target")
    return matches[0]


def override_for(pack: Pack, target: Target) -> Override | None:
    for tid in target.lineage:
        if tid in pack.overrides:
            return pack.overrides[tid]
    return None


def support(pack: Pack, target: Target) -> tuple[str | None, list[tuple[str, str]]]:
    """(reason it is unsupported or None, packages as (manager, name))."""
    ov = override_for(pack, target)
    if ov is not None and ov.unsupported:
        return f"unsupported on {target.id}: {ov.unsupported}", []
    pkgs = ov.packages if ov is not None and ov.packages is not None else pack.packages
    if pkgs and not any(m in pkgs for m in target.managers):
        have = ", ".join(sorted(pkgs))
        return f"not packaged for {target.id} (managers {', '.join(target.managers)}; pack has {have})", []
    return None, [(m, p) for m in target.managers for p in (pkgs or {}).get(m, ())]


def resolve_pack(pack: Pack, target: Target, prober: Prober) -> Resolved:
    ov = override_for(pack, target)
    reason, packages = support(pack, target)
    if reason is not None:
        return Resolved(pack, False, reason, override=ov)
    res = Resolved(pack, True, packages=packages, override=ov)

    pv = ov.probe_values if ov else {}
    groups = (
        ("link", pack.links if ov is None or ov.links is None else ov.links, res.links),
        ("system_file", pack.system_files if ov is None or ov.system_files is None else ov.system_files, res.system_files),
        ("unit", pack.units if ov is None or ov.units is None else ov.units, res.units),
        ("group", pack.groups, res.groups),
        ("replaces", pack.replaces, res.replaces),
    )
    for kind, items, sink in groups:
        for it in items:
            if prober.holds(it.when, target, pack, pv):
                sink.append(it)
            else:
                label = getattr(it, "dst", None) or getattr(it, "name", "")
                res.gated.append((f"{kind} {label}", f"when {' '.join(it.when)} is false"))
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
    collections: list[str]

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
    return Selection(list(packs), via, list(collections))


def resolve_selection(repo: Repo, sel: Selection, target: Target, prober: Prober) -> tuple[list[Resolved], list[str]]:
    """Returns supported packs in dependency order and warnings for skipped ones."""
    warnings: list[str] = []
    out: list[Resolved] = []
    for name in order_with_requires(repo, sel.names):
        res = resolve_pack(repo.packs[name], target, prober)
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
