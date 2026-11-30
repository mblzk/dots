"""state.json: what dots created, replaced or adopted, per pack."""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import re
import time
from pathlib import Path
from typing import Any, Iterator

from .model import MANAGERS, Ctx, DotsError
from .observe import invoking_user
from .validate import ENTRY_RE, NAME_RE, PACKAGE_RE, SYSTEM_PREFIXES, UNIT_RE, USER_RE, path_problem

STATE_SCHEMA = 1


def now_iso() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%S%z")


def write_json_atomic(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    with tmp.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, sort_keys=True)
        fh.write("\n")
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, path)


class State:
    def __init__(self, path: Path, data: dict[str, Any]):
        self.path = path
        self.data = data

    @classmethod
    def load(cls, state_dir: Path) -> State:
        path = state_dir / "state.json"
        if not path.exists():
            return cls(path, {"schema": STATE_SCHEMA, "packs": {}})
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise DotsError(f"cannot read {path}: {exc}") from None
        if data.get("schema") != STATE_SCHEMA:
            raise DotsError(f"{path}: unsupported state schema {data.get('schema')!r}")
        data.setdefault("packs", {})
        return cls(path, data)

    @property
    def exists(self) -> bool:
        return self.path.exists()

    @property
    def packs(self) -> dict[str, dict[str, Any]]:
        return self.data["packs"]

    @property
    def repo_root(self) -> str | None:
        return self.data.get("repo_root")

    @property
    def target(self) -> str | None:
        return self.data.get("target")

    @property
    def selection(self) -> list[str]:
        return list(self.data.get("selection", []))

    def item(self, pack: str, item_id: str) -> dict[str, Any] | None:
        return self.packs.get(pack, {}).get("items", {}).get(item_id)

    def find(self, item_id: str) -> tuple[str, dict[str, Any]] | None:
        for name, entry in self.packs.items():
            if item_id in entry.get("items", {}):
                return name, entry["items"][item_id]
        return None

    def record(self, pack: str, item_id: str, info: dict[str, Any]) -> None:
        entry = self.packs.setdefault(pack, {"items": {}})
        old = entry["items"].get(item_id, {})
        if "origin" in old and info.get("origin") in ("adopted", "present"):
            info = {**info, "origin": old["origin"]}
        if "backup" in old:
            # The first backup is the pre-dotfiles original; later ones stay listed in the backup index.
            info = {**info, "backup": old["backup"]}
        entry["items"][item_id] = info

    def forget(self, pack: str, item_id: str) -> None:
        self.packs.get(pack, {}).get("items", {}).pop(item_id, None)

    def drop_pack(self, pack: str) -> None:
        self.packs.pop(pack, None)
        self.data["selection"] = [p for p in self.selection if p != pack]

    def set_meta(self, repo_root: Path, target: str, selection: list[str]) -> None:
        self.data["repo_root"] = str(repo_root)
        self.data["target"] = target
        self.data["selection"] = selection

    def save(self) -> None:
        self.data["schema"] = STATE_SCHEMA
        self.data["updated"] = now_iso()
        write_json_atomic(self.path, self.data)


@contextlib.contextmanager
def locked(state_dir: Path) -> Iterator[None]:
    state_dir.mkdir(parents=True, exist_ok=True)
    with (state_dir / "lock").open("a") as fh:
        try:
            fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise DotsError(f"another dots run holds {state_dir / 'lock'}") from None
        try:
            yield
        finally:
            fcntl.flock(fh, fcntl.LOCK_UN)


STAMP_RE = re.compile(r"\d{8}T\d{6}_[0-9a-f]{6}")
STAMP_LEN = 22
HEX64_RE = re.compile(r"[0-9a-f]{64}")
ORIGINS = {"created", "replaced", "adopted", "present", "installed", "disabled"}
KEYS = {
    "link": {"kind", "dst", "link", "target", "origin"},
    "gen": {"kind", "dst", "sha", "origin"},
    "file": {"kind", "dst", "dst_rel", "mode", "owner", "group", "sha", "origin"},
    "unit": {"kind", "name", "scope", "origin"},
    "unit-off": {"kind", "name", "scope", "origin"},
    "package": {"kind", "manager", "name", "origin"},
    "group": {"kind", "name", "user", "origin"},
}


def validate_state(state: State, ctx: Ctx) -> None:
    """state.json is user-writable; everything in it must look exactly like what dots writes."""
    problems = []
    data = state.data
    if data.get("target") is not None and not (isinstance(data["target"], str) and NAME_RE.fullmatch(data["target"])):
        problems.append("target: invalid")
    if data.get("repo_root") is not None and not (isinstance(data["repo_root"], str) and data["repo_root"].startswith("/")):
        problems.append("repo_root: invalid")
    sel = data.get("selection", [])
    if not isinstance(sel, list) or not all(isinstance(p, str) and NAME_RE.fullmatch(p) for p in sel):
        problems.append("selection: invalid")
    if not isinstance(state.packs, dict):
        problems.append("packs: invalid")
    else:
        for pack, entry in state.packs.items():
            if not NAME_RE.fullmatch(pack) or not isinstance(entry, dict) or set(entry) != {"items"} or not isinstance(entry["items"], dict):
                problems.append(f"packs.{pack}: invalid")
                continue
            for aid, rec in entry["items"].items():
                why = record_problem(aid, rec, ctx)
                if why:
                    problems.append(f"packs.{pack}.items[{aid!r}]: {why}")
    if problems:
        raise DotsError(
            f"{state.path} was modified or is invalid; refusing to act on it:\n  "
            + "\n  ".join(problems)
            + "\nRestore it, or move it away so dots starts over (existing correct items are adopted)."
        )


def record_problem(aid: str, rec: Any, ctx: Ctx) -> str | None:
    if not isinstance(rec, dict):
        return "not an object"
    kind = rec.get("kind")
    if kind not in KEYS:
        return f"unknown kind {kind!r}"
    keys = set(rec)
    if not KEYS[kind] <= keys or keys - KEYS[kind] - ({"backup"} if kind in ("link", "gen", "file") else set()):
        return f"unexpected keys {sorted(keys)}"
    if rec["origin"] not in ORIGINS:
        return f"unknown origin {rec['origin']!r}"
    if any(not isinstance(v, str) for k, v in rec.items() if k != "mode"):
        return "non-string value"
    prefix, _, rest = aid.partition(":")
    if kind in ("link", "gen"):
        if prefix != kind or path_problem(rest) or not rest.startswith("~/") or rest == "~/":
            return "id is not a valid home path"
        if kind == "gen" and not (rest.startswith("~/.config/autostart/") and ENTRY_RE.fullmatch(rest[len("~/.config/autostart/"):])):
            return "generated file outside ~/.config/autostart"
        if rec["dst"] != str(ctx.expand(rest)):
            return "dst does not match the id"
        if kind == "link" and not (rec["link"].startswith("/") and rec["target"].startswith("/")):
            return "link target must be absolute"
        if kind == "gen" and not HEX64_RE.fullmatch(rec["sha"]):
            return "bad sha"
        if "backup" in rec and not user_backup_ok(rec["backup"], rest, ctx):
            return "backup path is not one dots creates"
        return None
    if kind == "file":
        rel = rec["dst_rel"]
        if aid != f"file:{rel}" or path_problem(rel) or not rel.startswith(SYSTEM_PREFIXES):
            return f"dst {rel!r} is not an allowed system path"
        if rec["dst"] != str(ctx.on_root(rel)):
            return "dst does not match the id"
        mode = rec["mode"]
        if not isinstance(mode, int) or isinstance(mode, bool) or not 0 <= mode <= 0o777 or mode & 0o022:
            return "bad mode"
        if not (USER_RE.fullmatch(rec["owner"]) and USER_RE.fullmatch(rec["group"]) and HEX64_RE.fullmatch(rec["sha"])):
            return "bad owner, group or sha"
        if "backup" in rec and not root_backup_ok(rec["backup"], rel, ctx):
            return "backup path is not one dots creates"
        return None
    if kind in ("unit", "unit-off"):
        if rec["scope"] not in ("system", "user") or not UNIT_RE.fullmatch(rec["name"]) or aid != f"{kind}:{rec['scope']}:{rec['name']}":
            return "bad unit"
        return None
    if kind == "package":
        if rec["manager"] not in MANAGERS or not PACKAGE_RE.fullmatch(rec["name"]) or aid != f"pkg:{rec['manager']}:{rec['name']}":
            return "bad package"
        return None
    if not USER_RE.fullmatch(rec["name"]) or aid != f"group:{rec['name']}":
        return "bad group"
    if rec["user"] != invoking_user():
        return f"group record for user {rec['user']!r}, but you are {invoking_user()!r}"
    return None


def user_backup_ok(backup: str, home_rel: str, ctx: Ctx) -> bool:
    base = ctx.state_dir / "backups"
    path = Path(backup)
    if os.path.normpath(backup) != backup or not path.is_relative_to(base):
        return False
    parts = path.relative_to(base).parts
    return len(parts) >= 3 and bool(STAMP_RE.fullmatch(parts[0])) and parts[1] == "home" and "/".join(parts[2:]) == home_rel[2:]


def root_backup_ok(backup: str, dst_rel: str, ctx: Ctx) -> bool:
    base = str(ctx.on_root("/var/backups/dotfiles")) + "/"
    if os.path.normpath(backup) != backup or not backup.startswith(base):
        return False
    rest = backup[len(base):]
    return bool(STAMP_RE.fullmatch(rest[:STAMP_LEN])) and rest[STAMP_LEN:] == dst_rel
