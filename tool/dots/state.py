"""state.json: what dots created, replaced or adopted, per pack."""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import time
from pathlib import Path
from typing import Any, Iterator

from .model import DotsError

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
