import json
import os
import shutil
import unittest
from pathlib import Path
from unittest import mock

from tests.helpers import Sandbox, snapshot


class UserPhaseCase(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self)
        self.alpha = self.sb.home / ".config/alpha"
        self.src = self.sb.repo / "configs/alpha"

    def apply(self, *extra: str) -> None:
        res = self.sb.run("apply", "alpha", "beta", "--user-only", "--yes", *extra)
        self.assertEqual(res.code, 0, res.out + res.err)

    def state(self) -> dict:
        return json.loads((self.sb.state / "state.json").read_text())

    def backups(self) -> list[dict]:
        out = []
        for index in sorted((self.sb.state / "backups").glob("*/index.json")):
            out += json.loads(index.read_text())["entries"]
        return out


class TestLinks(UserPhaseCase):
    def test_plan_writes_nothing(self) -> None:
        before = snapshot(self.sb.home, self.sb.root)
        res = self.sb.run("plan", "alpha", "beta")
        self.assertEqual(res.code, 2)
        self.assertIn("+ link ~/.config/alpha -> configs/alpha", res.out)
        self.assertFalse(self.sb.state.exists())
        self.assertEqual(snapshot(self.sb.home, self.sb.root), before)

    def test_apply_creates_links_and_records_state(self) -> None:
        self.apply()
        self.assertEqual(os.readlink(self.alpha), str(self.src))
        self.assertEqual(os.readlink(self.sb.home / ".beta.conf"), str(self.sb.repo / "configs/beta/beta.conf"))
        st = self.state()
        self.assertEqual(st["repo_root"], str(self.sb.repo))
        self.assertEqual(st["target"], "arch-laptop")
        self.assertEqual(st["selection"], ["alpha", "beta"])
        self.assertEqual(st["packs"]["alpha"]["items"]["link:~/.config/alpha"]["origin"], "created")

    def test_second_user_apply_changes_nothing(self) -> None:
        self.apply()
        before = snapshot(self.sb.home, self.sb.root, self.sb.state)
        res = self.sb.run("apply", "alpha", "beta", "--user-only", "--yes")
        self.assertEqual(res.code, 0)
        self.assertIn("nothing to do", res.out)
        self.assertEqual(snapshot(self.sb.home, self.sb.root, self.sb.state), before)

    def test_existing_correct_link_is_adopted(self) -> None:
        self.alpha.parent.mkdir(parents=True)
        self.alpha.symlink_to(self.src)
        before = os.lstat(self.alpha).st_mtime_ns
        res = self.sb.run("plan", "alpha")
        self.assertIn("= link ~/.config/alpha -> configs/alpha  (adopt)", res.out)
        self.assertIn("1 to adopt", res.out)
        self.apply()
        self.assertEqual(os.lstat(self.alpha).st_mtime_ns, before)
        self.assertEqual(self.state()["packs"]["alpha"]["items"]["link:~/.config/alpha"]["origin"], "adopted")
        self.assertEqual(self.backups(), [])

    def test_link_via_other_path_to_same_src_is_adopted(self) -> None:
        alias = self.sb.tmp / "alias"
        alias.symlink_to(self.sb.repo)
        self.alpha.parent.mkdir(parents=True)
        self.alpha.symlink_to(alias / "configs/alpha")
        self.assertIn("= link ~/.config/alpha", self.sb.run("plan", "alpha").out)

    def test_link_adopted_via_alias_is_removed_on_uninstall(self) -> None:
        alias = self.sb.tmp / "alias"
        alias.symlink_to(self.sb.repo)
        self.alpha.parent.mkdir(parents=True)
        self.alpha.symlink_to(alias / "configs/alpha")
        self.apply()
        self.assertEqual(self.state()["packs"]["alpha"]["items"]["link:~/.config/alpha"]["link"], str(alias / "configs/alpha"))
        res = self.sb.run("uninstall", "beta", "alpha", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertNotIn("changed since install", res.out)
        self.assertFalse(os.path.lexists(self.alpha))


class TestBackups(UserPhaseCase):
    def test_bug3_backups_of_earlier_runs_survive(self) -> None:
        """Bug 3: install.sh deleted ~/.config_backed_up on every run (install.sh:189-193)."""
        self.alpha.parent.mkdir(parents=True)
        self.alpha.mkdir()
        (self.alpha / "first").write_text("1")
        self.apply()
        os.unlink(self.alpha)
        self.alpha.mkdir()
        (self.alpha / "second").write_text("2")
        self.apply()
        entries = self.backups()
        self.assertEqual(len(entries), 2)
        self.assertEqual({os.listdir(e["backup"])[0] for e in entries}, {"first", "second"})
        self.assertEqual(len({os.path.dirname(os.path.dirname(e["backup"])) for e in entries}), 2)

    def test_bug4_files_and_foreign_symlinks_are_backed_up(self) -> None:
        """Bug 4: only directories were backed up; files/links were rm -rf'd (install.sh:242-252)."""
        (self.sb.home / ".beta.conf").write_text("my old beta\n")
        self.alpha.parent.mkdir(parents=True)
        foreign = self.sb.tmp / "foreign"
        foreign.mkdir()
        (foreign / "keep").write_text("x")
        self.alpha.symlink_to(foreign)
        plan = self.sb.run("plan", "alpha", "beta").out
        self.assertIn("! link ~/.config/alpha -> configs/alpha  (back up existing symlink -> ", plan)
        self.assertIn("! link ~/.beta.conf -> configs/beta/beta.conf  (back up existing file)", plan)
        self.apply()
        by_id = {e["id"]: e for e in self.backups()}
        self.assertEqual(Path(by_id["link:~/.beta.conf"]["backup"]).read_text(), "my old beta\n")
        self.assertEqual(os.readlink(by_id["link:~/.config/alpha"]["backup"]), str(foreign))
        self.assertTrue((foreign / "keep").exists())
        rec = self.state()["packs"]["beta"]["items"]["link:~/.beta.conf"]
        self.assertEqual(rec["origin"], "replaced")
        self.assertEqual(rec["backup"], by_id["link:~/.beta.conf"]["backup"])
        self.assertIn(by_id["link:~/.beta.conf"]["backup"], self.sb.run("list", "backups").out)

    def test_backup_keeps_directory_tree_and_mtimes(self) -> None:
        self.alpha.mkdir(parents=True)
        (self.alpha / "a.conf").write_text("a")
        os.utime(self.alpha / "a.conf", ns=(1, 1_000_000_000))
        self.apply()
        backup = self.backups()[0]["backup"]
        self.assertEqual(os.stat(os.path.join(backup, "a.conf")).st_mtime_ns, 1_000_000_000)


class TestFailedCreation(UserPhaseCase):
    def test_backup_is_in_state_even_if_creating_the_link_fails(self) -> None:
        conf = self.sb.home / ".beta.conf"
        conf.write_text("original\n")
        with mock.patch("dots.userexec.symlink_atomic", side_effect=OSError("disk full")):
            res = self.sb.run("apply", "alpha", "beta", "--user-only", "--yes")
        self.assertEqual(res.code, 1)
        self.assertFalse(os.path.lexists(conf))
        rec = self.state()["packs"]["beta"]["items"]["link:~/.beta.conf"]
        self.assertTrue(Path(rec["backup"]).is_file())
        res = self.sb.run("uninstall", "beta", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertEqual(conf.read_text(), "original\n")


class TestRefusals(UserPhaseCase):
    def test_dst_whose_parent_resolves_into_repo_is_refused(self) -> None:
        (self.sb.home / ".config").symlink_to(self.sb.repo / "configs")
        res = self.sb.run("plan", "alpha")
        self.assertEqual(res.code, 1)
        self.assertIn("parent resolves into the repo", res.out)
        res = self.sb.run("apply", "alpha", "--user-only", "--yes")
        self.assertEqual(res.code, 1)
        self.assertFalse(os.path.lexists(self.sb.repo / "configs/alpha/alpha"))

    def test_fake_root_needs_stub_bin_dir(self) -> None:
        env = self.sb.env()
        del env["DOTS_BIN_DIR"]
        from dots.cli import main

        import contextlib
        import io

        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = main(["plan", "alpha", *self.sb.args()], manifest_root=self.sb.repo, environ=env)
        self.assertEqual(code, 1)
        self.assertIn("needs DOTS_BIN_DIR", err.getvalue())


class TestRepoGuard(UserPhaseCase):
    def test_other_checkout_is_refused_then_moved(self) -> None:
        self.apply()
        other = self.sb.tmp / "other-checkout"
        shutil.copytree(self.sb.repo, other, symlinks=True)
        self.sb.repo = other
        res = self.sb.run("plan")
        self.assertEqual(res.code, 1)
        self.assertIn("--allow-repo-move", res.err)
        res = self.sb.run("apply", "--user-only", "--yes")
        self.assertEqual(res.code, 1)
        self.assertEqual(os.readlink(self.alpha), str(self.src))
        res = self.sb.run("apply", "--user-only", "--yes", "--allow-repo-move")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertIn("~ link ~/.config/alpha -> configs/alpha", res.out)
        self.assertEqual(os.readlink(self.alpha), str(other / "configs/alpha"))
        self.assertEqual(self.backups(), [])
        self.assertEqual(self.state()["repo_root"], str(other))


class TestRepoGuardWithoutState(UserPhaseCase):
    def test_links_into_another_checkout_are_not_moved(self) -> None:
        other = self.sb.tmp / "worktree"
        shutil.copytree(self.sb.repo, other, symlinks=True)
        self.alpha.parent.mkdir(parents=True)
        self.alpha.symlink_to(other / "configs/alpha")
        for argv in (("plan", "alpha"), ("apply", "alpha", "--user-only", "--yes")):
            res = self.sb.run(*argv)
            self.assertEqual(res.code, 1, res.out)
            self.assertIn(f"your links point into another checkout ({other})", res.err)
        self.assertEqual(os.readlink(self.alpha), str(other / "configs/alpha"))
        self.assertFalse((self.sb.state / "state.json").exists())
        res = self.sb.run("apply", "alpha", "--user-only", "--yes", "--allow-repo-move")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertEqual(os.readlink(self.alpha), str(self.src))

    def test_unrelated_foreign_link_is_still_just_replaced(self) -> None:
        self.alpha.parent.mkdir(parents=True)
        self.alpha.symlink_to(self.sb.tmp)
        self.assertEqual(self.sb.run("plan", "alpha").code, 2)


class TestStale(UserPhaseCase):
    def test_dropped_link_is_removed_and_backup_restored(self) -> None:
        (self.sb.home / ".beta.conf").write_text("original\n")
        self.apply()
        p = self.sb.repo / "packs/beta/pack.toml"
        p.write_text(p.read_text().split("[[link]]")[0])
        res = self.sb.run("plan", "alpha", "beta")
        self.assertIn("- link ~/.beta.conf  (no longer declared; restore backup", res.out)
        self.apply()
        self.assertEqual((self.sb.home / ".beta.conf").read_text(), "original\n")
        self.assertNotIn("link:~/.beta.conf", self.state()["packs"]["beta"]["items"])


if __name__ == "__main__":
    unittest.main()


class TestUserUnitFromLink(UserPhaseCase):
    """A pack that links its own user unit file and enables it (regression: the enable used
    to run before the link existed, so systemctl --user reported the unit missing)."""

    def setUp(self) -> None:
        super().setUp()
        pack = self.sb.repo / "packs/svc"
        pack.mkdir(parents=True)
        (pack / "README.md").write_text("# svc\n\n## What & why\nx\n\n## System changes\nx\n\n## Manual steps\nx\n\n## Troubleshooting\nx\n")
        (pack / "pack.toml").write_text(
            'schema = 1\nname = "svc"\ndescription = "user service from a linked unit file"\n\n'
            '[[unit]]\nname = "svc.service"\nscope = "user"\nenable = true\n\n'
            '[[link]]\nsrc = "configs/svc/svc.service"\ndst = "~/.config/systemd/user/svc.service"\n'
        )
        (self.sb.repo / "configs/svc").mkdir(parents=True)
        (self.sb.repo / "configs/svc/svc.service").write_text("[Service]\nExecStart=/bin/true\n[Install]\nWantedBy=default.target\n")

    def test_unit_is_enabled_after_its_unit_file_is_linked(self) -> None:
        res = self.sb.run("apply", "svc", "--user-only", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertTrue((self.sb.home / ".config/systemd/user/default.target.wants/svc.service").is_symlink())
        calls = self.sb.calls_of("systemctl")
        self.assertIn(["systemctl", "--user", "daemon-reload"], calls)
        self.assertLess(calls.index(["systemctl", "--user", "daemon-reload"]), calls.index(["systemctl", "--user", "enable", "--", "svc.service"]))
        self.assertIn("0 to create", self.sb.run("plan", "svc").out)
