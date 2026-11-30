import json
import os
import unittest

from tests.helpers import Sandbox

POLICY = "usr/share/polkit-1/actions/org.dots.qs.policy"
AUTOSTART = ".config/autostart/polkit-kde-authentication-agent-1.desktop"


class Case(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self)

    def apply(self, *argv: str) -> str:
        res = self.sb.run("apply", "--yes", *argv)
        self.assertEqual(res.code, 0, res.out + res.err)
        return res.out

    def process(self, pid: int, argv0: str) -> None:
        d = self.sb.root / "proc" / str(pid)
        d.mkdir(parents=True)
        (d / "cmdline").write_bytes(argv0.encode() + b"\0--flag\0")

    def state(self) -> dict:
        p = self.sb.state / "state.json"
        return json.loads(p.read_text()) if p.exists() else {}


class TestDoctor(Case):
    def test_full_schema_pack_checks(self) -> None:
        self.apply("qsfull")
        self.process(100, "/usr/bin/qs")
        res = self.sb.run("doctor", "-v")
        self.assertEqual(res.code, 0, res.out)
        for name in ("policy-points-at-helper", "action-registered", "kde-agent-gone", "bar-running", "path_secure /usr/local/bin/qs-helper"):
            self.assertIn(f"ok    {name}", res.out)
        self.assertIn(["pkaction", "--action-id", "org.dots.qs.manage"], self.sb.calls())
        self.assertEqual((self.sb.home / AUTOSTART).read_text(), "[Desktop Entry]\nHidden=true\n")

    def test_config_line_is_an_error_until_removed(self) -> None:
        self.apply("qsfull")
        lua = self.sb.home / ".config/hypr/hyprland.lua"
        lua.parent.mkdir(parents=True)
        lua.write_text('hl.exec_cmd("/usr/lib/polkit-kde-authentication-agent-1")\n')
        self.assertIn("still contains 'polkit-kde-authentication-agent-1'", self.sb.run("plan").out)
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 1)
        self.assertIn("FAIL  no 'polkit-kde-authentication-agent-1' in ~/.config/hypr/hyprland.lua", res.out)
        self.assertIn("hint: remove the polkit-kde exec line", res.out)
        lua.write_text("-- agent comes from the bar\n")
        self.assertEqual(self.sb.run("doctor").code, 0)

    def test_process_checks_and_doc_link(self) -> None:
        self.apply("qsfull")
        self.process(200, "/usr/lib/polkit-kde-authentication-agent-1")
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 0, "warn severity does not fail")
        self.assertIn("warn  kde-agent-gone: running", res.out)
        self.assertIn("warn  bar-running: not running", res.out)
        (self.sb.root / POLICY).write_text("<policyconfig/>\n")
        res = self.sb.run("doctor")
        self.assertIn("see: packs/qsfull/README.md#troubleshooting", res.out)

    def test_drift_is_reported(self) -> None:
        self.apply("qsfull")
        self.assertEqual(self.sb.run("doctor").code, 0)
        (self.sb.root / POLICY).write_text("tampered\n")
        link = self.sb.home / ".config/qsfull"
        os.unlink(link)
        link.mkdir()
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 1)
        self.assertIn("FAIL  file /usr/share/polkit-1/actions/org.dots.qs.policy", res.out)
        self.assertIn("drift: content differs", res.out)
        self.assertIn("FAIL  link ~/.config/qsfull -> configs/qsfull: drift: replaced by something else", res.out)

    def test_repo_update_is_only_a_warning(self) -> None:
        self.apply("qsfull")
        (self.sb.repo / "packs/qsfull/system/qs.policy").write_text('<a id="org.dots.qs.manage">/usr/local/bin/qs-helper</a>\n')
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 0, res.out)
        self.assertIn("outdated: the repo has a newer version", res.out)

    def test_insecure_parent_fails_path_secure(self) -> None:
        self.apply("qsfull")
        os.chmod(self.sb.root / "usr/local/bin", 0o777)
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 1)
        self.assertIn("path_secure /usr/local/bin/qs-helper", res.out)
        self.assertIn("group/other-writable", res.out)

    def test_missing_package(self) -> None:
        self.apply("alpha")
        (self.sb.root / "var/lib/pacman/local/alpha-pkg-1-1/desc").unlink()
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 1)
        self.assertIn("FAIL  pacman alpha-pkg: not installed", res.out)


class TestUninstall(Case):
    def test_uninstall_restores_pre_dotfiles_backup(self) -> None:
        old = self.sb.home / ".config/alpha"
        old.mkdir(parents=True)
        (old / "mine.conf").write_text("pre-dotfiles\n")
        policy = self.sb.root / POLICY
        policy.parent.mkdir(parents=True)
        policy.write_text("vendor policy\n")
        self.apply("qsfull")
        self.assertTrue(old.is_symlink())
        res = self.sb.run("uninstall", "qsfull", "alpha", "--dry-run")
        self.assertIn("restore backup", res.out)
        self.assertTrue(old.is_symlink(), "dry run changes nothing")
        res = self.sb.run("uninstall", "qsfull", "alpha", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertTrue(old.is_dir() and not old.is_symlink())
        self.assertEqual((old / "mine.conf").read_text(), "pre-dotfiles\n")
        self.assertEqual(policy.read_text(), "vendor policy\n")
        self.assertFalse((self.sb.root / "usr/local/bin/qs-helper").exists())
        self.assertFalse(os.path.lexists(self.sb.home / ".config/qsfull"))
        self.assertFalse(os.path.lexists(self.sb.home / AUTOSTART))
        self.assertTrue((self.sb.root / "var/lib/pacman/local/quickshell-1-1").exists(), "packages are kept")
        self.assertEqual(self.state()["packs"], {})
        self.assertEqual(self.state()["selection"], [])
        self.assertIn("(restored)", self.sb.run("list", "backups").out)

    def test_refused_while_required(self) -> None:
        self.apply("beta")
        res = self.sb.run("uninstall", "alpha", "--yes")
        self.assertEqual(res.code, 1)
        self.assertIn("beta requires alpha", res.err)
        self.assertTrue((self.sb.home / ".config/alpha").is_symlink())

    def test_modified_items_are_left_alone_unless_forced(self) -> None:
        self.apply("qsfull")
        helper = self.sb.root / "usr/local/bin/qs-helper"
        helper.write_text("#!/bin/sh\necho mine\n")
        res = self.sb.run("uninstall", "qsfull", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertIn("modified since install; left alone", res.out)
        self.assertEqual(helper.read_text(), "#!/bin/sh\necho mine\n")

    def test_force_stashes_modified_items(self) -> None:
        self.apply("qsfull")
        helper = self.sb.root / "usr/local/bin/qs-helper"
        helper.write_text("#!/bin/sh\necho mine\n")
        res = self.sb.run("uninstall", "qsfull", "--yes", "--force")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertFalse(helper.exists())
        stashed = list((self.sb.root / "var/backups/dotfiles").glob("*/usr/local/bin/qs-helper"))
        self.assertEqual([p.read_text() for p in stashed], ["#!/bin/sh\necho mine\n"])

    def test_remove_packages_only_what_dots_installed(self) -> None:
        self.sb.install_pkg("quickshell")
        self.apply("qsfull")
        res = self.sb.run("uninstall", "qsfull", "--yes", "--remove-packages")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertIn(["pacman", "-Rs", "--noconfirm", "--", "ttf-ibm-plex"], self.sb.calls())
        self.assertIn("was installed before dots; kept", res.out)
        self.assertIn("alpha", self.state()["packs"], "alpha was pulled in by requires and stays")


if __name__ == "__main__":
    unittest.main()
