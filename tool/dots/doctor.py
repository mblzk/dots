"""Health checks: drift of what dots manages plus the packs' own [[doctor]] checks."""

from __future__ import annotations

import os
import stat
from dataclasses import dataclass
from pathlib import Path

from .model import Check, CheckSpec, Ctx
from .observe import processes, read_groups
from .plan import Action, Plan
from .probes import Prober, read_text, run_probe
from .state import State
from .target import Resolved
from .userexec import try_command
from .validate import PROBE_CHECKS

COMMAND_TIMEOUT = 5


@dataclass
class Result:
    pack: str
    name: str
    severity: str
    ok: bool
    detail: str = ""
    hint: str = ""
    doc: str = ""


def path_secure(path: Path, ctx: Ctx) -> tuple[bool, str]:
    """The file and every ancestor up to the root are root-owned and not group/other-writable."""
    want_uid = os.getuid() if ctx.fake else 0
    cur = path
    while True:
        try:
            st = cur.lstat()
        except FileNotFoundError:
            return False, f"{cur} does not exist"
        if stat.S_ISLNK(st.st_mode):
            return False, f"{cur} is a symlink"
        if st.st_uid != want_uid:
            return False, f"{cur} is owned by uid {st.st_uid}"
        if st.st_mode & 0o022:
            return False, f"{cur} is group/other-writable ({stat.S_IMODE(st.st_mode):04o})"
        if cur == ctx.root or cur.parent == cur:
            return True, "secure"
        cur = cur.parent


def run_check(spec: CheckSpec, ctx: Ctx) -> tuple[bool, str]:
    k = spec.check
    if k in PROBE_CHECKS:
        ok = run_probe(spec, ctx)
        return ok, "" if ok else "probe is false"
    path = ctx.expand(spec.path) if spec.path else None
    if k == "path_secure":
        assert path is not None
        return path_secure(path, ctx)
    if k == "file_not_contains":
        assert path is not None and spec.contains is not None
        text = read_text(path)
        return text is None or spec.contains not in text, f"contains {spec.contains!r}"
    if k == "process_running":
        assert spec.process
        return spec.process in processes(ctx), "not running"
    if k == "command":
        return try_command(ctx, spec.argv, COMMAND_TIMEOUT)
    raise ValueError(k)


DRIFT = {
    ("link", "+"): ("error", "missing"),
    ("link", "~"): ("error", "points at another checkout or style"),
    ("link", "!"): ("error", "drift: replaced by something else"),
    ("file", "+"): ("error", "missing"),
    ("file", "!"): ("error", "drift: content differs from the repo and from what dots installed"),
    ("unit", "+"): ("error", "not enabled"),
    ("group", "+"): ("error", "not a member of the group"),
}


def from_action(a: Action, state: State) -> Result | None:
    if a.kind == "gated":
        return None
    name = a.label
    if a.op == "=":
        return Result(a.pack, name, "error", True)
    if a.op == "?":
        return Result(a.pack, name, "info", False, a.note)
    if a.kind == "package":
        sev = "warn" if a.phase == "aur" else "error"
        return Result(a.pack, name, sev, False, "not installed", "run: dots apply" + (" --aur" if a.phase == "aur" else ""))
    if a.kind == "file" and a.op == "~":
        rec = state.item(a.pack, a.id) or {}
        if a.note == "owner/mode":
            return Result(a.pack, name, "error", False, "owner or mode changed", "run: dots apply")
        if rec.get("sha") == a.data["expect"]:
            return Result(a.pack, name, "warn", False, "outdated: the repo has a newer version", "run: dots apply")
    if a.op == "-" and a.data.get("forget"):
        return Result(a.pack, name, "warn", False, "no longer declared", "run: dots apply")
    sev, detail = DRIFT.get((a.kind, a.op), ("error", f"would {a.op}"))
    return Result(a.pack, name, sev, False, detail, "run: dots plan to see the fix")


def explicit_checks(res: Resolved, prober: Prober) -> list[Check]:
    pack = res.pack
    out = [c for c in pack.doctor if prober.holds(c.when, pack)]
    for sf in res.system_files:
        out.append(Check(f"path_secure {sf.dst}", CheckSpec("path_secure", path=sf.dst), "error", "fix ownership/permissions of the file and its parents"))
    return out


def run(plan: Plan, prober: Prober, state: State) -> list[Result]:
    ctx = plan.ctx
    results: list[Result] = []
    for e in plan.errors:
        results.append(Result("-", "manifest/plan", "error", False, e))
    for p in plan.orphans:
        results.append(Result(p, "pack", "warn", False, "installed, but no longer in the repo", f"remove it with: ./dots uninstall {p}"))
    for a in plan.actions:
        r = from_action(a, state)
        if r is not None:
            results.append(r)
    groups = read_groups(ctx)
    for a in plan.actions:
        if a.kind == "group" and a.op == "=" and groups[a.data["name"]][0] not in os.getgroups():
            results.append(Result(a.pack, f"group {a.data['name']} active in this session", "warn", False, "re-login needed", "log out and back in"))
    for res in plan.packs:
        for c in explicit_checks(res, prober):
            ok, detail = run_check(c.spec, ctx)
            doc = f"packs/{res.name}/{c.doc}" if c.doc else ""
            results.append(Result(res.name, c.name, c.severity, ok, "" if ok else detail, c.hint, doc))
    return results


def render(results: list[Result], verbose: bool) -> tuple[str, int]:
    lines = []
    current = None
    errors = warns = oks = 0
    for r in results:
        if r.ok:
            oks += 1
        elif r.severity == "error":
            errors += 1
        elif r.severity == "warn":
            warns += 1
        if r.ok and not verbose:
            continue
        if r.severity == "info" and not r.ok and not verbose:
            continue
        if r.pack != current:
            current = r.pack
            lines.append(r.pack)
        tag = "ok" if r.ok else {"error": "FAIL", "warn": "warn", "info": "info"}[r.severity]
        line = f"  {tag:<5} {r.name}" + (f": {r.detail}" if r.detail else "")
        lines.append(line)
        if not r.ok and r.hint:
            lines.append(f"        hint: {r.hint}")
        if not r.ok and r.doc:
            lines.append(f"        see: {r.doc}")
    lines.append(f"doctor: {oks} ok, {errors} error(s), {warns} warning(s)")
    return "\n".join(lines), errors
