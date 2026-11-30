import json
import os
import shutil
import subprocess
import unittest
from pathlib import Path

from dots import rootbatch
from dots.model import Ctx
from dots.pkgmgr import PackageDb
from dots.plan import build_plan
from dots.probes import Prober
from dots.state import State
from dots.target import get_target, resolve_selection, select
from dots.validate import load_repo
from tests.helpers import BIN, Sandbox, snapshot

POLICY = "/usr/share/polkit-1/actions/org.dots.qs.policy"
SERVICE = "/etc/systemd/system/qs-charge-limit.service"


class RootCase(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self)

    def thresholds(self, on: bool) -> None:
        p = self.sb.root / "sys/class/power_supply/BAT0/charge_control_end_threshold"
        if on:
            p.write_text("80\n")
        elif p.exists():
            p.unlink()

    def apply(self, *argv: str, code: int = 0) -> str:
        res = self.sb.run("apply", "--yes", *argv)
        self.assertEqual(res.code, code, res.out + res.err)
        return res.out

    def state(self) -> dict:
        return json.loads((self.sb.state / "state.json").read_text())


class TestIdempotency(RootCase):
    def test_bug5_second_apply_is_a_noop_with_identical_tree(self) -> None:
        """Bug 5: install.sh relinked and reinstalled every run (install.sh:138, 252, 290)."""
        self.thresholds(True)
        self.apply("-c", "all", "--aur")
        pacman = self.sb.calls_of("pacman")
        self.assertEqual(len(pacman), 1, "one transaction")
        self.assertEqual(pacman[0][1:5], ["-S", "--needed", "--noconfirm", "--"])
        self.assertEqual(sorted(pacman[0][5:]), ["alpha-pkg", "beta-pkg", "gamma-pkg", "quickshell", "ttf-ibm-plex", "zonly-pkg"])
        self.assertEqual(self.sb.calls_of("yay"), [["yay", "-S", "--needed", "--noconfirm", "--", "beta-aur"]])
        calls = len(self.sb.calls())
        before = snapshot(self.sb.home, self.sb.root, self.sb.state)
        out = self.apply("--aur")
        self.assertIn("nothing to do", out)
        self.assertEqual(len(self.sb.calls()), calls, "no tool was run")
        self.assertEqual(snapshot(self.sb.home, self.sb.root, self.sb.state), before)
        self.assertEqual(self.sb.run("plan").code, 0)

    def test_state_records_origins(self) -> None:
        self.sb.install_pkg("alpha-pkg")
        self.apply("alpha", "beta")
        items = {k: v for p in self.state()["packs"].values() for k, v in p["items"].items()}
        self.assertEqual(items["pkg:pacman:alpha-pkg"]["origin"], "present")
        self.assertEqual(items["pkg:pacman:beta-pkg"]["origin"], "installed")
        self.assertNotIn("pkg:aur:beta-aur", items)

    def test_aur_needs_flag_and_runs_as_user(self) -> None:
        out = self.apply("beta")
        self.assertIn("? aur beta-aur  (skipped: needs --aur)", out)
        self.assertEqual(self.sb.calls_of("yay"), [])
        self.assertEqual(self.sb.run("plan", "beta").code, 2)
        script = self.sb.run("plan", "beta", "--show-root-script").out
        self.assertNotIn("yay", script.split("root script:")[1])

    def test_sysupgrade(self) -> None:
        self.apply("alpha", "--sysupgrade")
        self.assertEqual(self.sb.calls_of("pacman")[0][1], "-Syu")


class TestFailures(RootCase):
    def test_bug6_failed_package_install_leaves_home_untouched(self) -> None:
        """Bug 6: install.sh deleted the old config before installing (install.sh:252 vs 280)."""
        old = self.sb.home / ".config/alpha"
        old.mkdir(parents=True)
        (old / "mine").write_text("keep me")
        self.sb.fail.add("pacman")
        out = self.apply("alpha", code=1)
        self.assertIn("stopped before the user phase", out)
        self.assertTrue(old.is_dir() and not old.is_symlink())
        self.assertEqual((old / "mine").read_text(), "keep me")
        self.assertFalse((self.sb.state / "backups").exists())
        self.sb.fail.clear()
        self.apply("alpha")
        self.assertTrue(old.is_symlink())

    def test_hash_mismatch_between_plan_and_apply_aborts(self) -> None:
        dst = self.sb.root / POLICY.lstrip("/")
        dst.parent.mkdir(parents=True)
        dst.write_text("<policyconfig>old</policyconfig>\n")
        repo = load_repo(self.sb.repo)
        ctx = Ctx(self.sb.repo, self.sb.repo, self.sb.home, self.sb.root, self.sb.state, BIN)
        target = get_target(repo, "arch-laptop")
        prober = Prober(repo, ctx)
        packs, _ = resolve_selection(repo, select(repo, ["qsfull"], []), target, prober)
        plan = build_plan(ctx, target, packs, State.load(self.sb.state), PackageDb(ctx))
        self.assertIn("!", {a.op for a in plan.actions if a.id == f"file:{POLICY}"})
        dst.write_text("<policyconfig>edited after the plan</policyconfig>\n")
        script = rootbatch.build_script(plan.actions, ctx, target)
        assert script is not None
        code, done = rootbatch.run(script, ctx)
        self.assertEqual(code, 3)
        self.assertNotIn(f"file:{POLICY}", done)
        self.assertIn("file:/usr/local/bin/qs-helper", done)
        self.assertEqual(dst.read_text(), "<policyconfig>edited after the plan</policyconfig>\n")


class TestSystemFiles(RootCase):
    def test_foreign_system_file_is_backed_up_under_var_backups(self) -> None:
        dst = self.sb.root / POLICY.lstrip("/")
        dst.parent.mkdir(parents=True)
        dst.write_text("old policy\n")
        out = self.sb.run("plan", "qsfull").out
        self.assertIn(f"! file {POLICY}", out)
        self.assertIn("diff: +", out)
        self.apply("qsfull")
        rec = self.state()["packs"]["qsfull"]["items"][f"file:{POLICY}"]
        self.assertEqual(rec["origin"], "replaced")
        self.assertTrue(rec["backup"].startswith(str(self.sb.root / "var/backups/dotfiles")))
        self.assertEqual(Path(rec["backup"]).read_text(), "old policy\n")
        self.assertEqual(dst.read_bytes(), (self.sb.repo / "packs/qsfull/system/qs.policy").read_bytes())
        self.assertEqual(os.stat(self.sb.root / "usr/local/bin/qs-helper").st_mode & 0o777, 0o755)

    def test_package_owned_dst_is_refused(self) -> None:
        self.sb.own_file("polkit", POLICY)
        res = self.sb.run("plan", "qsfull")
        self.assertEqual(res.code, 1)
        self.assertIn("belongs to package 'polkit'", res.out)
        self.assertEqual(self.apply("qsfull", code=1).count("error:"), 1)
        self.assertEqual(self.sb.calls(), [])

    def test_system_dst_resolving_into_repo_is_refused(self) -> None:
        (self.sb.root / "usr/local").mkdir(parents=True)
        (self.sb.root / "usr/local/bin").symlink_to(self.sb.repo / "configs")
        res = self.sb.run("plan", "qsfull")
        self.assertEqual(res.code, 1)
        self.assertIn("refusing /usr/local/bin/qs-helper: its parent resolves into the repo", res.out)

    def test_bug2_values_are_quoted_in_the_root_script(self) -> None:
        """Bug 2: install.sh built commands by string concatenation and eval (install.sh:164, 262, 280)."""
        odd = self.sb.tmp / "it's a $(repo) `here`"
        shutil.copytree(self.sb.repo, odd, symlinks=True)
        self.sb.repo = odd
        script = self.sb.run("plan", "qsfull", "--show-root-script").out.split("root script:\n", 1)[1]
        self.assertEqual(subprocess.run(["bash", "-n"], input=script, text=True).returncode, 0)
        self.apply("qsfull")
        self.assertEqual((self.sb.root / "usr/local/bin/qs-helper").read_bytes(), (odd / "packs/qsfull/system/qs-helper").read_bytes())
        self.assertFalse((self.sb.tmp / "repo)").exists())


class TestProbeGating(RootCase):
    def test_probe_on_installs_and_probe_off_removes(self) -> None:
        self.thresholds(False)
        out = self.sb.run("plan", "qsfull").out
        self.assertIn(f"? system_file {SERVICE}  (skipped: when battery-thresholds is false)", out)
        self.assertNotIn("enable", out)
        self.thresholds(True)
        self.apply("qsfull")
        wants = self.sb.root / "etc/systemd/system/multi-user.target.wants/qs-charge-limit.service"
        self.assertTrue(wants.is_symlink())
        self.assertTrue((self.sb.root / SERVICE.lstrip("/")).is_file())
        self.thresholds(False)
        out = self.sb.run("plan", "qsfull").out
        self.assertIn(f"- file {SERVICE}", out)
        self.assertIn("- disable qs-charge-limit.service (system)", out)
        self.apply("qsfull", "--user-only")
        self.assertTrue(os.path.lexists(wants), "--user-only leaves root items alone")
        self.assertIn(f"file:{SERVICE}", self.state()["packs"]["qsfull"]["items"], "and keeps them in state")
        self.apply("qsfull")
        self.assertFalse(os.path.lexists(wants))
        self.assertFalse((self.sb.root / SERVICE.lstrip("/")).exists())
        self.assertIn(["systemctl", "disable", "--now", "--", "qs-charge-limit.service"], self.sb.calls())
        self.assertEqual(self.sb.run("plan", "qsfull").code, 0)


class TestSystemdUnits(RootCase):
    def edit_pack(self, old: str, new: str) -> None:
        p = self.sb.repo / "packs/qsfull/pack.toml"
        text = p.read_text()
        self.assertIn(old, text)
        p.write_text(text.replace(old, new))

    def test_daemon_reload_for_unit_files_under_usr_local(self) -> None:
        self.thresholds(True)
        self.edit_pack('dst = "/etc/systemd/system/qs-charge-limit.service"', 'dst = "/usr/local/lib/systemd/system/qs-charge-limit.service"')
        self.edit_pack("enable = true\nnow = true", "enable = false\nnow = false")
        script = self.sb.run("plan", "qsfull", "--show-root-script").out.split("root script:\n", 1)[1]
        self.assertIn("systemctl daemon-reload", script)

    def test_unit_without_install_section_cannot_be_enabled(self) -> None:
        self.thresholds(True)
        svc = self.sb.repo / "packs/qsfull/system/qs-charge-limit.service"
        svc.write_text(svc.read_text().split("[Install]")[0])
        res = self.sb.run("plan", "qsfull")
        self.assertEqual(res.code, 1)
        self.assertIn("qs-charge-limit.service has no [Install] section", res.out)


class TestDebian(RootCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self, os_id="debian", battery=False)

    def test_apt_install_and_skip_report(self) -> None:
        out = self.apply("-c", "all")
        self.assertIn("warning: skip qsfull: unsupported on debian-server", out)
        self.assertIn("warning: skip gamma: not packaged for debian-server", out)
        self.assertEqual(self.sb.calls_of("apt-get")[0], ["apt-get", "update"])
        self.assertEqual(self.sb.calls_of("apt-get")[1][-3:], ["--", "alpha-deb", "zonly-pkg"])
        self.assertEqual(self.sb.calls_of("pacman"), [])
        self.assertEqual(self.sb.run("plan").code, 0)


if __name__ == "__main__":
    unittest.main()
