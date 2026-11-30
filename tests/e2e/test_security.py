"""Regressions for the security review of 55beae9..de7ed6a."""

import os
import unittest

from dots import rootbatch
from dots.model import Ctx
from dots.pkgmgr import PackageDb
from dots.plan import Plan, build_plan
from dots.probes import Prober
from dots.state import State
from dots.target import get_target, resolve_selection, select
from dots.validate import load_repo
from tests.helpers import BIN, Sandbox

HELPER = "usr/local/bin/qs-helper"


def api_plan(sb: Sandbox, *packs: str) -> tuple[Plan, Ctx]:
    repo = load_repo(sb.repo)
    ctx = Ctx(sb.repo, sb.repo, sb.home, sb.root, sb.state, BIN)
    target = get_target(repo, "arch-laptop")
    resolved, _ = resolve_selection(repo, select(repo, list(packs), []), target, Prober(repo, ctx))
    return build_plan(ctx, target, resolved, State.load(sb.state), PackageDb(ctx)), ctx


class TestSourceToctou(unittest.TestCase):
    """HIGH 1: dots_put hashed the repo file, then install re-opened it."""

    def setUp(self) -> None:
        self.sb = Sandbox(self)
        self.src = self.sb.repo / "packs/qsfull/system/qs-helper"

    def test_script_installs_the_verified_copy(self) -> None:
        plan, ctx = api_plan(self.sb, "qsfull")
        script = rootbatch.build_script(plan.actions, ctx, plan.target)
        assert script is not None
        self.assertIn('cp -P -- "$src" "$copy"', script)
        self.assertIn('[ "$(dots_sha "$copy")" = "$src_sha" ]', script)
        self.assertIn('install -m "$mode" -- "$copy" "$tmp"', script)
        self.assertNotIn('"$src" "$tmp"', script)

    def test_source_swapped_for_symlink_after_plan_is_refused(self) -> None:
        plan, ctx = api_plan(self.sb, "qsfull")
        outside = self.sb.tmp / "secret"
        outside.write_bytes(self.src.read_bytes())
        self.src.unlink()
        self.src.symlink_to(outside)
        script = rootbatch.build_script(plan.actions, ctx, plan.target)
        assert script is not None
        code, done = rootbatch.run(script, ctx)
        self.assertEqual(code, 3)
        self.assertNotIn(f"file:/{HELPER}", done)
        self.assertFalse((self.sb.root / HELPER).exists())

    def test_symlinked_source_is_refused_at_plan_time(self) -> None:
        twin = self.src.with_name("qs-helper.real")
        twin.write_bytes(self.src.read_bytes())
        self.src.unlink()
        self.src.symlink_to(twin.name)
        res = self.sb.run("plan", "qsfull")
        self.assertEqual(res.code, 1)
        self.assertIn("must be a regular file, not a symlink", res.err)


if __name__ == "__main__":
    unittest.main()
