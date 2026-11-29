from __future__ import annotations

import contextlib
import hashlib
import io
import os
import shlex
import shutil
import tempfile
import unittest
from dataclasses import dataclass
from pathlib import Path

from dots.cli import main

REPO_ROOT = Path(__file__).resolve().parents[1]
FIXTURE = REPO_ROOT / "tests" / "fixtures" / "repo"
BIN = REPO_ROOT / "tests" / "bin"


@dataclass
class Result:
    code: int
    out: str
    err: str


class Sandbox:
    """Fake home, root and state dir plus a private copy of a manifest repo."""

    def __init__(self, test: unittest.TestCase, repo: Path | None = FIXTURE, os_id: str = "arch", battery: bool = True):
        self.tmp = Path(tempfile.mkdtemp(prefix="dots-test-"))
        test.addCleanup(shutil.rmtree, self.tmp, True)
        if repo is None:
            self.repo = REPO_ROOT
        else:
            self.repo = self.tmp / "repo"
            shutil.copytree(repo, self.repo, symlinks=True)
        self.home = self.tmp / "home"
        self.root = self.tmp / "root"
        self.state = self.tmp / "state"
        self.log = self.tmp / "stub.log"
        self.home.mkdir()
        (self.root / "etc").mkdir(parents=True)
        (self.root / "etc/os-release").write_text(f"ID={os_id}\n")
        (self.root / "etc/group").write_text("root:x:0:\nwheel:x:998:\nsystemd-journal:x:190:\n")
        (self.root / "var/lib/pacman/local").mkdir(parents=True)
        (self.root / "var/lib/dpkg").mkdir(parents=True)
        (self.root / "var/lib/dpkg/status").write_text("")
        (self.root / "run/systemd/system").mkdir(parents=True)
        if battery:
            (self.root / "sys/class/power_supply/BAT0").mkdir(parents=True)
        self.fail: set[str] = set()

    def env(self) -> dict[str, str]:
        env = {k: v for k, v in os.environ.items() if not k.startswith("DOTS_")}
        env.update(
            DOTS_BIN_DIR=str(BIN),
            DOTS_STUB_LOG=str(self.log),
            DOTS_STUB_FAIL=" ".join(sorted(self.fail)),
            DOTS_PRIV="false",
        )
        return env

    def args(self) -> list[str]:
        return ["--home", str(self.home), "--root", str(self.root), "--state-dir", str(self.state)]

    def run(self, *argv: str) -> Result:
        out, err = io.StringIO(), io.StringIO()
        env = self.env()
        saved = dict(os.environ)
        os.environ.clear()
        os.environ.update(env)
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                try:
                    code = main([*argv, *self.args()], manifest_root=self.repo, environ=env)
                except SystemExit as exc:
                    code = int(exc.code or 0)
        finally:
            os.environ.clear()
            os.environ.update(saved)
        return Result(code, out.getvalue(), err.getvalue())

    def install_pkg(self, name: str) -> None:
        d = self.root / "var/lib/pacman/local" / f"{name}-1-1"
        d.mkdir(parents=True, exist_ok=True)
        (d / "desc").write_text(f"%NAME%\n{name}\n\n%VERSION%\n1-1\n")

    def own_file(self, pkg: str, path: str) -> None:
        self.install_pkg(pkg)
        (self.root / "var/lib/pacman/local" / f"{pkg}-1-1" / "files").write_text(f"%FILES%\n{path.lstrip('/')}\n")

    def calls(self) -> list[list[str]]:
        if not self.log.exists():
            return []
        return [shlex.split(line) for line in self.log.read_text().splitlines() if line.strip()]

    def calls_of(self, tool: str) -> list[list[str]]:
        return [c for c in self.calls() if c[0] == tool]


def snapshot(*dirs: Path) -> dict[str, tuple]:
    """Every entry with type, mode, mtime and content, to prove nothing changed."""
    snap: dict[str, tuple] = {}
    for base in dirs:
        if not base.exists():
            continue
        for dirpath, dirnames, filenames in os.walk(base, followlinks=False):
            for name in [*dirnames, *filenames, "."]:
                p = Path(dirpath) / name if name != "." else Path(dirpath)
                st = p.lstat()
                if p.is_symlink():
                    entry: tuple = ("l", os.readlink(p), st.st_mtime_ns)
                elif p.is_dir():
                    entry = ("d", st.st_mode, st.st_mtime_ns)
                else:
                    entry = ("f", st.st_mode, st.st_mtime_ns, hashlib.sha256(p.read_bytes()).hexdigest())
                snap[str(p)] = entry
    return snap
