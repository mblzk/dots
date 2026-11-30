"""Turn resolved packs plus observations into a list of classified actions. Writes nothing."""

from __future__ import annotations

import difflib
import grp
import os
import pwd
import secrets
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from .model import ROOT_MANAGERS, Ctx, Target
from .observe import group_member, inspect, invoking_user, parent_in_repo, sha256_bytes, sha256_file, unit_enabled
from .pkgmgr import PackageDb
from .probes import read_text
from .state import State
from .target import Resolved

CHANGE_OPS = "+~!-"
UNIT_DIRS = ("/etc/systemd/", "/usr/local/lib/systemd/")
# Membership in these is close to root; adding the user is allowed but always called out.
PRIVILEGED_GROUPS = {"wheel", "sudo", "root", "adm", "disk", "docker", "lxd", "libvirt", "kvm"}
AUTOSTART_HIDDEN = b"[Desktop Entry]\nHidden=true\n"
OP_WORDS = {"+": "create", "~": "update", "!": "replace", "-": "remove"}


@dataclass
class Action:
    op: str
    kind: str
    pack: str
    id: str
    label: str
    phase: str
    adopt: bool = False
    note: str = ""
    data: dict[str, Any] = field(default_factory=dict)

    @property
    def is_change(self) -> bool:
        return self.op in CHANGE_OPS


@dataclass
class Plan:
    ctx: Ctx
    target: Target
    packs: list[Resolved]
    stamp: str
    actions: list[Action] = field(default_factory=list)
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    def changes(self) -> list[Action]:
        return [a for a in self.actions if a.is_change]

    def adoptions(self) -> list[Action]:
        return [a for a in self.actions if a.adopt]

    def phase(self, name: str) -> list[Action]:
        return [a for a in self.actions if a.phase == name and a.is_change]


def new_stamp() -> str:
    return time.strftime("%Y%m%dT%H%M%S") + "_" + secrets.token_hex(3)


def other_checkout(realpath: str | None, src_rel: str, repo: Path) -> str | None:
    """The root of another checkout if realpath is the same src_rel below a different directory."""
    if not realpath:
        return None
    parts, tail = Path(realpath).parts, Path(src_rel).parts
    if len(parts) <= len(tail) or parts[-len(tail):] != tail:
        return None
    root = Path(*parts[: -len(tail)])
    return str(root) if root != Path(os.path.realpath(repo)) and root.is_dir() else None


def describe(info: Any) -> str:
    if info.is_link:
        return f"symlink -> {info.link_target}"
    return {"dir": "directory", "file": "file"}.get(info.kind, info.kind)


class Planner:
    def __init__(self, ctx: Ctx, target: Target, state: State, db: PackageDb):
        self.ctx = ctx
        self.target = target
        self.state = state
        self.db = db

    def ledger(self, dst_rel: str) -> str:
        return str(self.ctx.on_root(f"/var/lib/dotfiles/ledger{dst_rel}"))

    def unit_ledger(self, name: str) -> str:
        return str(self.ctx.on_root(f"/var/lib/dotfiles/ledger-units/system/{name}"))

    def read_ledger(self, path: str) -> list[str] | None:
        """Lines of a ledger entry, if it is a root-owned regular file (anything else is not trusted)."""
        p = Path(path)
        want_uid = os.getuid() if self.ctx.fake else 0
        try:
            st = p.lstat()
        except OSError:
            return None
        if p.is_symlink() or not p.is_file() or st.st_uid != want_uid:
            return None
        return (read_text(p) or "").splitlines()

    def ledger_entry(self, dst_rel: str) -> tuple[str, str] | None:
        """(sha installed by root, the pre-dotfiles backup root made) for a system file."""
        lines = self.read_ledger(self.ledger(dst_rel))
        if not lines:
            return None
        return lines[0], lines[1] if len(lines) > 1 else ""

    def ledger_sha(self, dst_rel: str) -> str | None:
        entry = self.ledger_entry(dst_rel)
        return entry[0] if entry else None

    def root_backup(self, stamp: str, dst: str) -> str:
        return str(self.ctx.on_root(f"/var/backups/dotfiles/{stamp}{dst}"))

    def package(self, res: Resolved, manager: str, name: str) -> Action:
        aid = f"pkg:{manager}:{name}"
        phase = "root" if manager in ROOT_MANAGERS else "aur"
        data = {"manager": manager, "name": name}
        if name in self.db.installed(manager):
            return Action("=", "package", res.name, aid, f"{manager} {name}", phase, self.state.item(res.name, aid) is None, data=data)
        note = "needs apply --aur" if phase == "aur" else ""
        return Action("+", "package", res.name, aid, f"{manager} {name}", phase, note=note, data=data)

    def link(self, res: Resolved, src_rel: str, dst_rel: str, errors: list[str]) -> Action | None:
        ctx = self.ctx
        aid = f"link:{dst_rel}"
        src = ctx.repo / src_rel
        dst = ctx.expand(dst_rel)
        label = f"link {dst_rel} -> {src_rel}"
        if not os.path.lexists(src):
            errors.append(f"{res.name}: {src_rel} does not exist in {ctx.repo}")
            return None
        if parent_in_repo(dst, ctx.repo):
            errors.append(f"{res.name}: refusing {dst_rel}: its parent resolves into the repo ({os.path.realpath(dst.parent)})")
            return None
        want = os.path.realpath(src)
        data = {"src": str(src), "dst": str(dst), "target": want}
        info = inspect(dst)
        rec = self.state.item(res.name, aid)
        if not info.exists:
            return Action("+", "link", res.name, aid, label, "user", data=data)
        if info.is_link and info.realpath == want:
            adopt = rec is None or rec.get("target") != want or rec.get("link") != info.link_target
            return Action("=", "link", res.name, aid, label, "user", adopt, data={**data, "observed": info.link_target})
        if info.is_link and rec is not None and rec.get("link") == info.link_target:
            return Action("~", "link", res.name, aid, label, "user", note=f"was -> {info.link_target}", data=data)
        data = {**data, "backup": True}
        other = other_checkout(info.realpath, src_rel, ctx.repo) if info.is_link else None
        if other:
            data["other_checkout"] = other
        return Action("!", "link", res.name, aid, label, "user", note=f"back up existing {describe(info)}", data=data)

    def generated(self, res: Resolved, dst_rel: str, content: bytes, errors: list[str]) -> Action | None:
        aid = f"gen:{dst_rel}"
        dst = self.ctx.expand(dst_rel)
        label = f"file {dst_rel} (generated)"
        if parent_in_repo(dst, self.ctx.repo):
            errors.append(f"{res.name}: refusing {dst_rel}: its parent resolves into the repo")
            return None
        sha = sha256_bytes(content)
        data = {"dst": str(dst), "content": content.decode(), "sha": sha}
        info = inspect(dst)
        rec = self.state.item(res.name, aid)
        if not info.exists:
            return Action("+", "gen", res.name, aid, label, "user", data=data)
        if info.kind == "file" and info.sha == sha:
            return Action("=", "gen", res.name, aid, label, "user", rec is None, data=data)
        if info.kind == "file" and rec is not None and rec.get("sha") == info.sha:
            return Action("~", "gen", res.name, aid, label, "user", data={**data, "old": str(dst)})
        return Action("!", "gen", res.name, aid, label, "user", note=f"back up existing {describe(info)}", data={**data, "backup": True, "old": str(dst)})

    def system_file(self, res: Resolved, sf: Any, stamp: str, errors: list[str]) -> Action | None:
        ctx = self.ctx
        aid = f"file:{sf.dst}"
        src = ctx.repo / sf.src
        dst = ctx.on_root(sf.dst)
        label = f"file {sf.dst} ({sf.mode:04o} {sf.owner}:{sf.group}) <- {sf.src}"
        if src.is_symlink() or not src.is_file():
            errors.append(f"{res.name}: {sf.src} must be a regular file (not a symlink) in {ctx.repo}")
            return None
        owner_pkg = self.db.owner_of(sf.dst)
        if owner_pkg:
            errors.append(f"{res.name}: refusing {sf.dst}: it belongs to package {owner_pkg!r}; put an override elsewhere")
            return None
        if parent_in_repo(dst, ctx.repo):
            errors.append(f"{res.name}: refusing {sf.dst}: its parent resolves into the repo")
            return None
        src_sha = sha256_file(src)
        info = inspect(dst)
        rec = self.state.item(res.name, aid)
        data = {
            "src": str(src), "src_sha": src_sha, "dst": str(dst), "dst_rel": sf.dst, "mode": sf.mode,
            "owner": sf.owner, "group": sf.group, "expect": info.sha or "absent", "backup": "",
            "ledger": self.ledger(sf.dst),
        }
        if not info.exists:
            return Action("+", "file", res.name, aid, label, "root", data=data)
        if info.kind != "file":
            errors.append(f"{res.name}: refusing {sf.dst}: existing {describe(info)} is not a regular file")
            return None
        meta_ok = info.mode == sf.mode and self.owner_ok(info, sf)
        if info.sha == src_sha and meta_ok:
            return Action("=", "file", res.name, aid, label, "root", rec is None, data=data)
        if info.sha == src_sha:
            return Action("~", "file", res.name, aid, label, "root", note="owner/mode", data=data)
        if rec is not None and rec.get("sha") == info.sha:
            return Action("~", "file", res.name, aid, label, "root", data=data)
        data["backup"] = self.root_backup(stamp, sf.dst)
        return Action("!", "file", res.name, aid, label, "root", note="back up existing file", data=data)

    def owner_ok(self, info: Any, sf: Any) -> bool:
        if self.ctx.fake:
            return info.uid == os.getuid()
        try:
            return info.uid == pwd.getpwnam(sf.owner).pw_uid and info.gid == grp.getgrnam(sf.group).gr_gid
        except KeyError:
            return False

    def unit(self, res: Resolved, name: str, scope: str, now: bool, errors: list[str]) -> Action | None:
        aid = f"unit:{scope}:{name}"
        phase = "root" if scope == "system" else "user"
        label = f"enable {'--now ' if now else ''}{name} ({scope})"
        data = {"name": name, "scope": scope, "now": now}
        if unit_enabled(name, scope, self.ctx):
            return Action("=", "unit", res.name, aid, label, phase, self.state.item(res.name, aid) is None, data=data)
        if scope == "system":
            data["ledger"] = self.unit_ledger(name)
        text = self.unit_text(res, name, scope)
        if text is not None and "[Install]" not in (line.strip() for line in text.splitlines()):
            errors.append(f"{res.name}: {name} has no [Install] section, so it cannot be enabled; set enable = false")
            return None
        return Action("+", "unit", res.name, aid, label, phase, data=data)

    def unit_text(self, res: Resolved, name: str, scope: str) -> str | None:
        """The unit file as it will be after apply: the pack's own copy, else the installed one."""
        for sf in res.system_files:
            if sf.dst.startswith(UNIT_DIRS) and sf.dst.rsplit("/", 1)[1] == name:
                return read_text(self.ctx.repo / sf.src)
        dirs = (
            [str(self.ctx.home / ".config/systemd/user"), "/etc/systemd/user", "/usr/lib/systemd/user"]
            if scope == "user"
            else ["/etc/systemd/system", "/usr/local/lib/systemd/system", "/usr/lib/systemd/system"]
        )
        for d in dirs:
            path = Path(d) / name if d.startswith(str(self.ctx.home)) else self.ctx.on_root(f"{d}/{name}")
            text = read_text(path)
            if text is not None:
                return text
        return None

    def group(self, res: Resolved, name: str, errors: list[str]) -> Action | None:
        aid = f"group:{name}"
        user = invoking_user()
        member = group_member(user, name, self.ctx)
        data = {"name": name, "user": user}
        if member is None:
            errors.append(f"{res.name}: group missing: {name!r} does not exist in /etc/group (dots does not create groups)")
            return None
        label = f"group {name} for {user}"
        if member:
            return Action("=", "group", res.name, aid, label, "root", self.state.item(res.name, aid) is None, data=data)
        return Action("+", "group", res.name, aid, label, "root", note="takes effect after re-login", data=data)

    def unit_off(self, res: Resolved, name: str, scope: str) -> Action:
        aid = f"unit-off:{scope}:{name}"
        phase = "root" if scope == "system" else "user"
        data = {"name": name, "scope": scope}
        if unit_enabled(name, scope, self.ctx):
            return Action("-", "unit-off", res.name, aid, f"disable --now {name} ({scope}, replaced)", phase, data=data)
        return Action("=", "unit-off", res.name, aid, f"{name} ({scope}) not enabled", phase, self.state.item(res.name, aid) is None, data=data)

    def removal(self, pack: str, aid: str, rec: dict[str, Any], *, force: bool, remove_packages: bool = False, declared_elsewhere: bool = False) -> Action:
        """Undo one recorded item. '?' means it is only forgotten."""
        kind = rec.get("kind", "")
        ctx = self.ctx
        restore = rec.get("backup", "")
        data = {**rec, "restore": restore, "forget": True}
        if kind == "link":
            dst = Path(rec["dst"])
            info = inspect(dst)
            label = f"link {ctx.display(dst)}"
            if not info.exists:
                if restore:
                    return Action("-", kind, pack, aid, label, "user", note=self.restore_note(restore), data={**data, "absent": True})
                return Action("?", kind, pack, aid, label, "user", note="already gone", data=data)
            if info.is_link and info.link_target == rec.get("link"):
                return Action("-", kind, pack, aid, label, "user", note=self.restore_note(restore), data=data)
            if force:
                return Action("-", kind, pack, aid, label, "user", note="changed since install; backed up first", data={**data, "stash": True})
            return Action("?", kind, pack, aid, label, "user", note=f"changed since install ({describe(info)}); left alone", data=data)
        if kind in ("gen", "file"):
            dst = Path(rec["dst"])
            info = inspect(dst)
            phase = "root" if kind == "file" else "user"
            label = f"file {ctx.display(dst)}"
            data["expect"] = info.sha or "absent"
            if kind == "file":
                data["ledger"] = self.ledger(rec["dst_rel"])
                entry = self.ledger_entry(rec["dst_rel"])
                if entry is None:
                    data["warn"] = f"state lists {rec['dst_rel']} but root has no ledger entry for it; dropped from state, file left alone"
                    return Action("?", kind, pack, aid, label, phase, note="dots has no root ledger entry for it; left alone", data=data)
                if restore and restore != entry[1]:
                    data["warn"] = f"recorded backup for {rec['dst_rel']} is not the one root made; not restoring it"
                    restore = data["restore"] = ""
            if not info.exists:
                if kind == "file":
                    return Action("-", kind, pack, aid, label, phase, note=("already gone; clear ledger; " + self.restore_note(restore)).rstrip("; "), data=data)
                if restore:
                    return Action("-", kind, pack, aid, label, phase, note=self.restore_note(restore), data={**data, "absent": True})
                return Action("?", kind, pack, aid, label, phase, note="already gone", data=data)
            installed_sha = self.ledger_sha(rec["dst_rel"]) if kind == "file" else rec.get("sha")
            if info.sha == rec.get("sha") == installed_sha:
                return Action("-", kind, pack, aid, label, phase, note=self.restore_note(restore), data=data)
            if force:
                stash = self.root_backup(new_stamp(), rec.get("dst_rel", "")) if kind == "file" else True
                return Action("-", kind, pack, aid, label, phase, note="modified since install; backed up first", data={**data, "stash": stash})
            return Action("?", kind, pack, aid, label, phase, note="modified since install; left alone", data=data)
        if kind == "unit":
            phase = "root" if rec["scope"] == "system" else "user"
            label = f"disable {rec['name']} ({rec['scope']})"
            enabled = unit_enabled(rec["name"], rec["scope"], ctx)
            if rec.get("origin") != "created":
                return Action("?", kind, pack, aid, label, phase, note="was enabled before dots; left alone", data=data)
            if rec["scope"] == "user":
                if enabled:
                    return Action("-", kind, pack, aid, label, phase, data=data)
                return Action("?", kind, pack, aid, label, phase, note="already disabled", data=data)
            data["ledger"] = self.unit_ledger(rec["name"])
            if self.read_ledger(data["ledger"]) is None:
                data["warn"] = f"state lists system unit {rec['name']} but root has no ledger entry for it; dropped from state, unit left alone"
                return Action("?", kind, pack, aid, label, phase, note="dots has no root ledger entry for it; left alone", data=data)
            return Action("-", kind, pack, aid, label, phase, note="" if enabled else "already disabled; clear ledger", data=data)
        if kind == "unit-off":
            label = f"{rec['name']} ({rec['scope']}) stays disabled"
            return Action("?", kind, pack, aid, label, "user", note="re-enable it yourself if wanted", data=data)
        if kind == "group":
            label = f"group {rec['name']} for {rec['user']}"
            if rec.get("origin") != "created":
                return Action("?", kind, pack, aid, label, "root", note="was a member before dots; left alone", data=data)
            if not group_member(rec["user"], rec["name"], ctx):
                return Action("?", kind, pack, aid, label, "root", note="already not a member", data=data)
            return Action("-", kind, pack, aid, label, "root", note="takes effect after re-login", data=data)
        if kind == "package":
            label = f"{rec['manager']} {rec['name']}"
            phase = "root"
            if not remove_packages:
                return Action("?", kind, pack, aid, label, phase, note="kept (use --remove-packages)", data=data)
            if rec.get("origin") != "installed":
                return Action("?", kind, pack, aid, label, phase, note="was installed before dots; kept", data=data)
            if declared_elsewhere:
                return Action("?", kind, pack, aid, label, phase, note="still needed by another pack; kept", data=data)
            return Action("-", kind, pack, aid, label, phase, data=data)
        return Action("?", kind, pack, aid, aid, "user", note="unknown item kind; forgotten", data=data)

    @staticmethod
    def restore_note(restore: str) -> str:
        return f"restore backup {restore}" if restore else ""


def build_plan(ctx: Ctx, target: Target, packs: list[Resolved], state: State, db: PackageDb) -> Plan:
    plan = Plan(ctx, target, packs, new_stamp())
    pl = Planner(ctx, target, state, db)
    for res in packs:
        actions: list[Action | None] = []
        actions += [pl.package(res, m, n) for m, n in res.packages]
        actions += [pl.group(res, g.name, plan.errors) for g in res.groups]
        for g in res.groups:
            if g.name in PRIVILEGED_GROUPS:
                plan.warnings.append(f"{res.name}: adds you to the privileged group {g.name!r}")
        actions += [pl.system_file(res, sf, plan.stamp, plan.errors) for sf in res.system_files]
        actions += [pl.unit(res, u.name, u.scope, u.now, plan.errors) for u in res.units if u.enable]
        for r in res.replaces:
            if r.kind in ("system_unit", "user_unit"):
                actions.append(pl.unit_off(res, r.name, "system" if r.kind == "system_unit" else "user"))
            elif r.kind == "xdg_autostart":
                actions.append(pl.generated(res, f"~/.config/autostart/{r.name}", AUTOSTART_HIDDEN, plan.errors))
            elif r.kind == "package" and r.name in db.pacman | db.apt:
                plan.warnings.append(f"{res.name}: replaced package {r.name!r} is still installed; remove it yourself")
            elif r.kind == "config_line":
                text = read_text(ctx.expand(r.name))
                if text is not None and r.contains in text:
                    plan.warnings.append(f"{res.name}: {r.name} still contains {r.contains!r}" + (f" ({r.hint})" if r.hint else ""))
        actions += [pl.link(res, ln.src, ln.dst, plan.errors) for ln in res.links]
        declared = [a for a in actions if a is not None]
        ids = {a.id for a in declared}
        for aid, rec in state.packs.get(res.name, {}).get("items", {}).items():
            if aid not in ids:
                act = pl.removal(res.name, aid, rec, force=False)
                act.note = ("no longer declared; " + act.note).rstrip("; ")
                declared.append(act)
        plan.actions += declared
        plan.warnings += [a.data["warn"] for a in declared if a.data.get("warn")]
        for what, why in res.gated:
            plan.actions.append(Action("?", "gated", res.name, f"gated:{what}", what, "none", note=f"skipped: {why}"))
    return plan


def build_uninstall(ctx: Ctx, target: Target, names: list[str], state: State, db: PackageDb, *, force: bool, remove_packages: bool) -> Plan:
    plan = Plan(ctx, target, [], new_stamp())
    pl = Planner(ctx, target, state, db)
    keep_pkgs = {
        aid for other, entry in state.packs.items() if other not in names for aid in entry.get("items", {}) if aid.startswith("pkg:")
    }
    for name in [p for p in reversed(list(state.packs)) if p in names]:
        items = list(state.packs.get(name, {}).get("items", {}).items())
        for aid, rec in reversed(items):
            plan.actions.append(
                pl.removal(name, aid, rec, force=force, remove_packages=remove_packages, declared_elsewhere=aid in keep_pkgs)
            )
    plan.warnings += [a.data["warn"] for a in plan.actions if a.data.get("warn")]
    return plan


def diff_text(action: Action) -> list[str]:
    if action.kind == "file":
        new = Path(action.data["src"]).read_text(encoding="utf-8", errors="replace")
    elif action.kind == "gen":
        new = action.data["content"]
    else:
        return []
    dst = Path(action.data["dst"])
    old = read_text(dst) if dst.is_file() and not dst.is_symlink() else ""
    return list(difflib.unified_diff((old or "").splitlines(), new.splitlines(), str(dst), "new", lineterm=""))


def render(plan: Plan, *, full_diff: bool = False) -> str:
    out = []
    current = None
    for a in plan.actions:
        if a.pack != current:
            current = a.pack
            out.append(a.pack)
        note = a.note
        if a.adopt:
            note = ("adopt; " + note).rstrip("; ")
        line = f"  {a.op} {a.label}" + (f"  ({note})" if note else "")
        out.append(line)
        if a.op in "~!" and a.kind in ("file", "gen"):
            diff = diff_text(a)
            if full_diff:
                out += ["      " + d for d in diff]
            elif diff:
                added = sum(1 for d in diff[2:] if d.startswith("+"))
                removed = sum(1 for d in diff[2:] if d.startswith("-"))
                out.append(f"      diff: +{added} -{removed} lines (--full-diff to show)")
    for w in plan.warnings:
        out.append(f"warning: {w}")
    for e in plan.errors:
        out.append(f"error: {e}")
    counts = {op: sum(1 for a in plan.actions if a.op == op) for op in CHANGE_OPS}
    summary = ", ".join(f"{counts[op]} to {OP_WORDS[op]}" for op in CHANGE_OPS)
    out.append(f"summary: {summary}, {len(plan.adoptions())} to adopt")
    return "\n".join(out)


def record_of(a: Action, origin: str, backup: str = "") -> dict[str, Any]:
    d = a.data
    if a.kind == "link":
        rec = {"kind": "link", "dst": d["dst"], "link": d.get("observed") or d["src"], "target": d["target"]}
    elif a.kind == "gen":
        rec = {"kind": "gen", "dst": d["dst"], "sha": d["sha"]}
    elif a.kind == "file":
        rec = {k: d[k] for k in ("dst", "dst_rel", "mode", "owner", "group")} | {"kind": "file", "sha": d["src_sha"]}
    elif a.kind in ("unit", "unit-off"):
        rec = {"kind": a.kind, "name": d["name"], "scope": d["scope"]}
    elif a.kind == "package":
        rec = {"kind": "package", "manager": d["manager"], "name": d["name"]}
    elif a.kind == "group":
        rec = {"kind": "group", "name": d["name"], "user": d["user"]}
    else:
        raise ValueError(a.kind)
    rec["origin"] = origin
    if backup:
        rec["backup"] = backup
    return rec


def origin_for(a: Action, state: State) -> str:
    if a.op == "=":
        return "present" if a.kind == "package" else "adopted"
    if a.op == "!":
        return "replaced"
    if a.op == "-" and a.kind == "unit-off":
        return "disabled"
    if a.op == "~":
        old = state.item(a.pack, a.id) or {}
        return old.get("origin", "created")
    return "installed" if a.kind == "package" else "created"
