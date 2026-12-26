"""Declarative, read-only probes. They never start processes."""

from __future__ import annotations

import glob
from pathlib import Path

from .model import CheckSpec, Ctx, DotsError, Pack, Repo


def os_release(ctx: Ctx) -> dict[str, str]:
    for cand in ("etc/os-release", "usr/lib/os-release"):
        path = ctx.root / cand
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        out = {}
        for line in text.splitlines():
            key, sep, val = line.strip().partition("=")
            if not sep or key.startswith("#"):
                continue
            val = val.strip()
            if len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
                val = val[1:-1]
            out[key] = val
        return out
    return {}


def os_ids(ctx: Ctx) -> list[str]:
    rel = os_release(ctx)
    ids = [rel.get("ID", ""), *rel.get("ID_LIKE", "").split()]
    return list(dict.fromkeys(i for i in ids if i))


def read_text(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


def run_probe(spec: CheckSpec, ctx: Ctx) -> bool:
    k = spec.check
    if k == "glob_exists":
        assert spec.path
        return bool(glob.glob(str(ctx.expand(spec.path))))
    if k == "file_contains":
        assert spec.path and spec.contains is not None
        text = read_text(ctx.expand(spec.path))
        return text is not None and spec.contains in text
    raise DotsError(f"{k} is not a probe")


class Prober:
    """Evaluates named probes, each at most once."""

    def __init__(self, repo: Repo, ctx: Ctx):
        self.repo = repo
        self.ctx = ctx
        self.cache: dict[tuple[str, str], bool] = {}

    def value(self, name: str, pack: Pack | None = None) -> bool:
        spec = self.repo.probes.get(name)
        owner = ""
        if spec is None and pack is not None:
            spec = pack.probes.get(name)
            owner = pack.name
        if spec is None:
            raise DotsError(f"unknown probe {name!r}")
        key = (owner, name)
        if key not in self.cache:
            self.cache[key] = run_probe(spec, self.ctx)
        return self.cache[key]

    def holds(self, conds: tuple[str, ...], pack: Pack | None = None) -> bool:
        return all(self.value(c.lstrip("!"), pack) != c.startswith("!") for c in conds)
