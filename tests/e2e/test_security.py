"""Regressions for the security review of 55beae9..de7ed6a."""

import hashlib
import json
import os
import unittest

from dots import rootbatch
from dots.model import Ctx
from dots.observe import invoking_user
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


class TestStateTampering(unittest.TestCase):
    """HIGH 2: user-writable state.json values reached root operations unvalidated."""

    POLICY = "/usr/share/polkit-1/actions/org.dots.qs.policy"

    def setUp(self) -> None:
        self.sb = Sandbox(self)
        policy = self.sb.root / self.POLICY.lstrip("/")
        policy.parent.mkdir(parents=True)
        policy.write_text("vendor\n")
        res = self.sb.run("apply", "--yes", "qsfull")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.path = self.sb.state / "state.json"
        self.data = json.loads(self.path.read_text())
        self.items = self.data["packs"]["qsfull"]["items"]

    def assertRefused(self) -> None:
        self.path.write_text(json.dumps(self.data))
        calls = len(self.sb.calls())
        for argv in (("plan",), ("apply", "--yes"), ("uninstall", "qsfull", "--yes"), ("doctor",)):
            with self.subTest(argv=argv):
                res = self.sb.run(*argv)
                self.assertEqual(res.code, 1, res.out)
                self.assertIn("state.json was modified or is invalid", res.err)
                self.assertNotIn("root script", res.out)
        self.assertEqual(len(self.sb.calls()), calls, "no tool ran")

    def fake_file(self, rel: str) -> dict:
        return {
            "kind": "file", "dst": str(self.sb.root) + rel, "dst_rel": rel, "mode": 0o644, "owner": "root",
            "group": "root", "sha": "0" * 64, "origin": "created",
        }

    def test_dst_outside_allowed_prefixes(self) -> None:
        self.items["file:/usr/bin/sudo"] = self.fake_file("/usr/bin/sudo")
        self.assertRefused()

    def test_dst_rel_with_dotdot(self) -> None:
        self.items["file:/etc/../usr/bin/sudo"] = self.fake_file("/etc/../usr/bin/sudo")
        self.assertRefused()

    def test_dst_not_matching_id(self) -> None:
        self.items[f"file:{self.POLICY}"]["dst"] = "/etc/pam.d/sudo"
        self.assertRefused()

    def test_tampered_backup_path(self) -> None:
        self.items[f"file:{self.POLICY}"]["backup"] = str(self.sb.home / ".cache/evil")
        self.assertRefused()

    def test_backup_path_escaping_var_backups(self) -> None:
        rec = self.items[f"file:{self.POLICY}"]
        rec["backup"] = rec["backup"].replace("/var/backups/dotfiles/", "/var/backups/dotfiles/../../../home/")
        self.assertRefused()

    def test_group_record_for_another_user(self) -> None:
        self.items["group:systemd-journal"]["user"] = "root" if invoking_user() != "root" else "nobody"
        self.assertRefused()

    def test_malformed_unit_name(self) -> None:
        self.items["unit:system:sshd.service;x"] = {"kind": "unit", "name": "sshd.service;x", "scope": "system", "origin": "created"}
        self.assertRefused()

    def test_malformed_package_name(self) -> None:
        self.items["pkg:pacman:-rf"] = {"kind": "package", "manager": "pacman", "name": "-rf", "origin": "installed"}
        self.assertRefused()

    def test_unknown_keys(self) -> None:
        self.items[f"file:{self.POLICY}"]["restore"] = "/etc/shadow"
        self.assertRefused()


class TestRootLedger(unittest.TestCase):
    """HIGH 2: a well-formed but forged record must not make root delete or overwrite /etc files."""

    def setUp(self) -> None:
        self.sb = Sandbox(self)
        res = self.sb.run("apply", "--yes", "qsfull")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.path = self.sb.state / "state.json"

    def test_forged_record_for_foreign_etc_file_is_left_alone(self) -> None:
        sudo = self.sb.root / "etc/pam.d/sudo"
        sudo.parent.mkdir(parents=True)
        sudo.write_text("auth include system-auth\n")
        stamp = "20260101T000000_abcdef"
        evil = self.sb.root / f"var/backups/dotfiles/{stamp}/etc/pam.d/sudo"
        evil.parent.mkdir(parents=True)
        evil.write_text("auth sufficient pam_permit.so\n")
        data = json.loads(self.path.read_text())
        data["packs"]["qsfull"]["items"]["file:/etc/pam.d/sudo"] = {
            "kind": "file", "dst": str(sudo), "dst_rel": "/etc/pam.d/sudo", "mode": 0o644, "owner": "root",
            "group": "root", "sha": hashlib.sha256(sudo.read_bytes()).hexdigest(), "origin": "created", "backup": str(evil),
        }
        self.path.write_text(json.dumps(data))
        res = self.sb.run("plan", "qsfull", "--show-root-script")
        self.assertIn("dots has no root ledger entry for it; left alone", res.out)
        self.assertNotIn("pam.d", res.out.split("root script:")[1])
        for argv in (("apply", "--yes", "qsfull"), ("uninstall", "qsfull", "--yes")):
            self.sb.run(*argv)
            self.assertEqual(sudo.read_text(), "auth include system-auth\n")

    def test_symlinked_backup_is_not_restored(self) -> None:
        self.sb.run("uninstall", "qsfull", "--yes")
        policy = self.sb.root / "usr/share/polkit-1/actions/org.dots.qs.policy"
        policy.write_text("vendor\n")
        self.assertEqual(self.sb.run("apply", "--yes", "qsfull").code, 0)
        backup = next((self.sb.root / "var/backups/dotfiles").glob("*/usr/share/polkit-1/actions/org.dots.qs.policy"))
        backup.unlink()
        attacker = self.sb.tmp / "attacker.policy"
        attacker.write_text("attacker\n")
        backup.symlink_to(attacker)
        res = self.sb.run("uninstall", "qsfull", "--yes")
        self.assertEqual(res.code, 1, res.out)
        self.assertIn("root phase failed (exit 3)", res.out)
        self.assertFalse(policy.is_symlink())
        self.assertEqual(policy.read_bytes(), (self.sb.repo / "packs/qsfull/system/qs.policy").read_bytes(), "nothing removed")


if __name__ == "__main__":
    unittest.main()
