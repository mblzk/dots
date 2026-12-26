"""Behaviour of styles, system_dir, reload, restart and removed packs."""

import json
import os
import shutil
import stat
import unittest
from pathlib import Path
from unittest import mock

from dots.model import Ctx
from dots.userexec import try_command
from tests.helpers import Sandbox, snapshot

RELOAD_ALPHA = ["yay", "--reload-alpha"]
RELOAD_BETA = ["yay", "--reload-beta"]
DAEMON_RELOAD = ["systemctl", "--user", "daemon-reload"]
TRY_RESTART = ["systemctl", "--user", "try-restart", "--", "alpha.service"]


class Case(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self)
        self.repo = self.sb.repo
        self.alpha = self.sb.home / ".config/alpha"
        self.beta = self.sb.home / ".beta.conf"
        self.qsfull = self.sb.home / ".config/qsfull"

    # repo building

    def write(self, rel: str, text: str = "x\n") -> Path:
        p = self.repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
        return p

    def symlink(self, rel: str, target: str) -> None:
        p = self.repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.symlink_to(target)

    def style(self, name: str, files: dict[str, str] | None = None, toml: str = "") -> None:
        self.write(f"styles/{name}/style.toml", toml)
        for rel, text in (files or {}).items():
            self.write(f"styles/{name}/{rel}", text)

    def dark(self, toml: str = 'description = "Dark desktop"\n') -> None:
        """A style replacing the configs of both alpha and beta."""
        self.style("dark", {"alpha/dark.conf": "dark alpha\n", "beta/beta.conf": "dark beta\n"}, toml)

    def extend(self, pack: str, toml: str) -> None:
        p = self.repo / "packs" / pack / "pack.toml"
        p.write_text(p.read_text() + "\n" + toml)

    def target_style(self, name: str) -> None:
        p = self.repo / "targets/arch-laptop.toml"
        p.write_text(p.read_text().replace("[expect]", f'style = "{name}"\n\n[expect]'))

    # running

    def apply(self, *argv: str) -> str:
        res = self.sb.run("apply", "--yes", *argv)
        self.assertEqual(res.code, 0, res.out + res.err)
        return res.out + res.err

    def refused(self, *argv: str, names: tuple[str, ...]) -> None:
        """plan and apply exit 1, name the culprit and change nothing."""
        before = snapshot(self.sb.home, self.sb.root, self.sb.state)
        calls = self.sb.calls()
        for cmd in (("plan",), ("apply", "--yes")):
            res = self.sb.run(*cmd, *argv)
            self.assertEqual(res.code, 1, res.out + res.err)
            for name in names:
                self.assertIn(name, res.out + res.err)
        self.assertEqual(snapshot(self.sb.home, self.sb.root, self.sb.state), before)
        self.assertEqual(self.sb.calls(), calls)

    # observing

    def state(self) -> dict:
        return json.loads((self.sb.state / "state.json").read_text())

    def points_at(self, link: Path, rel: str) -> None:
        self.assertEqual(os.readlink(link), str(self.repo / rel))

    def assert_no_backups(self) -> None:
        entries = []
        for index in (self.sb.state / "backups").glob("*/index.json"):
            entries += json.loads(index.read_text())["entries"]
        self.assertEqual(entries, [])

    def installed(self, pkg: str) -> bool:
        return (self.sb.root / "var/lib/pacman/local" / f"{pkg}-1-1").exists()

    def process(self, pid: int, argv0: str) -> None:
        d = self.sb.root / "proc" / str(pid)
        d.mkdir(parents=True)
        (d / "cmdline").write_bytes(argv0.encode() + b"\0--flag\0")

    def forget_calls(self) -> None:
        self.sb.log.unlink(missing_ok=True)


class TestSources(Case):
    def test_list_styles_shows_base_and_every_style(self) -> None:
        self.dark()
        self.style("plain")
        res = self.sb.run("list", "styles")
        self.assertEqual(res.code, 0, res.out + res.err)
        for word in ("base", "dark", "Dark desktop", "plain"):
            self.assertIn(word, res.out)

    def test_folder_and_single_file_links_come_from_the_style(self) -> None:
        self.dark()
        self.apply("alpha", "beta", "--style", "dark")
        self.points_at(self.alpha, "styles/dark/alpha")
        self.points_at(self.beta, "styles/dark/beta/beta.conf")
        self.assertEqual(self.beta.read_text(), "dark beta\n")

    def test_style_folder_replaces_base_folder_without_merging(self) -> None:
        self.dark()
        self.apply("alpha", "--style", "dark")
        self.assertEqual(os.listdir(self.alpha), ["dark.conf"])

    def test_source_missing_from_style_falls_back_to_configs(self) -> None:
        self.style("partial", {"alpha/p.conf": "p\n"})
        self.apply("alpha", "beta", "--style", "partial")
        self.points_at(self.alpha, "styles/partial/alpha")
        self.points_at(self.beta, "configs/beta/beta.conf")

    def test_sources_under_packs_are_never_styled(self) -> None:
        original = (self.repo / "packs/qsfull/system/qs-helper").read_text()
        self.style(
            "dark",
            {
                "packs/qsfull/system/qs-helper": "#!/bin/sh\necho styled\n",
                "qsfull/system/qs-helper": "#!/bin/sh\necho styled\n",
            },
        )
        self.apply("qsfull", "--style", "dark")
        self.assertEqual((self.sb.root / "usr/local/bin/qs-helper").read_text(), original)


class TestPrecedence(Case):
    def setUp(self) -> None:
        super().setUp()
        self.dark()
        self.style("light", {"alpha/light.conf": "light\n"})

    def test_default_is_base(self) -> None:
        self.apply("alpha")
        self.points_at(self.alpha, "configs/alpha")

    def test_target_style_is_used_when_nothing_else_is_given(self) -> None:
        self.target_style("light")
        self.apply("alpha")
        self.points_at(self.alpha, "styles/light/alpha")

    def test_option_beats_target(self) -> None:
        self.target_style("light")
        self.apply("alpha", "--style", "dark")
        self.points_at(self.alpha, "styles/dark/alpha")

    def test_remembered_beats_target_and_option_beats_remembered(self) -> None:
        self.apply("alpha", "--style", "dark")
        self.target_style("light")
        self.assertIn("nothing to do", self.apply())
        self.points_at(self.alpha, "styles/dark/alpha")
        self.apply("--style", "light")
        self.points_at(self.alpha, "styles/light/alpha")
        self.assertEqual(self.state()["style"], "light")

    def test_remembered_base_beats_target(self) -> None:
        self.target_style("light")
        self.apply("alpha", "--style", "base")
        self.assertIn("nothing to do", self.apply())
        self.points_at(self.alpha, "configs/alpha")

    def test_apply_remembers_the_style_for_plan_apply_and_doctor(self) -> None:
        self.apply("alpha", "--style", "dark")
        self.assertEqual(self.state()["style"], "dark")
        before = snapshot(self.sb.home, self.sb.root, self.sb.state)
        self.assertEqual(self.sb.run("plan").code, 0)
        self.assertIn("nothing to do", self.apply())
        self.assertEqual(snapshot(self.sb.home, self.sb.root, self.sb.state), before)
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 0, res.out + res.err)
        os.unlink(self.alpha)
        self.alpha.symlink_to(self.repo / "configs/alpha")
        self.assertEqual(self.sb.run("doctor").code, 1, "base link is drift under the dark style")

    def test_plan_with_style_does_not_remember_it(self) -> None:
        self.apply("alpha")
        self.assertEqual(self.sb.run("plan", "--style", "dark").code, 2)
        self.assertEqual(self.sb.run("plan").code, 0)


class TestSwitching(Case):
    def links(self) -> dict[str, str]:
        return {str(p): os.readlink(p) for p in (self.alpha, self.beta, self.qsfull)}

    def test_switch_covers_every_installed_pack_and_base_restores_them(self) -> None:
        self.dark()
        self.write("styles/dark/qsfull/shell.qml", "// dark\n")
        self.apply("beta", "qsfull")
        original = self.links()
        self.apply("alpha", "--style", "dark")
        self.points_at(self.alpha, "styles/dark/alpha")
        self.points_at(self.beta, "styles/dark/beta/beta.conf")
        self.points_at(self.qsfull, "styles/dark/qsfull")
        self.apply("alpha", "--style", "base")
        self.assertEqual(self.links(), original)
        self.assert_no_backups()

    def test_switch_between_styles_makes_no_backups(self) -> None:
        self.dark()
        self.style("light", {"beta/beta.conf": "light beta\n"})
        self.apply("beta", "--style", "dark")
        self.apply("--style", "light")
        self.points_at(self.alpha, "configs/alpha")
        self.points_at(self.beta, "styles/light/beta/beta.conf")
        self.assert_no_backups()


class TestSharing(Case):
    def test_relative_file_and_folder_symlinks_into_configs_work(self) -> None:
        self.symlink("styles/share/alpha/alpha.conf", "../../../configs/alpha/alpha.conf")
        self.symlink("styles/share/alpha/qs", "../../../configs/qsfull")
        self.symlink("styles/share/beta/beta.conf", "../../../configs/beta/beta.conf")
        self.style("share")
        self.apply("alpha", "beta", "--style", "share")
        self.points_at(self.alpha, "styles/share/alpha")
        self.assertEqual((self.alpha / "alpha.conf").read_text(), (self.repo / "configs/alpha/alpha.conf").read_text())
        self.assertEqual((self.alpha / "qs/shell.qml").read_text(), (self.repo / "configs/qsfull/shell.qml").read_text())
        self.assertEqual(self.beta.read_text(), (self.repo / "configs/beta/beta.conf").read_text())

    def test_base_restores_links_after_a_style_that_is_only_symlinks(self) -> None:
        self.symlink("styles/share/alpha", "../../configs/alpha")
        self.symlink("styles/share/beta/beta.conf", "../../../configs/beta/beta.conf")
        self.style("share")
        self.apply("alpha", "beta")
        self.apply("--style", "share")
        self.apply("--style", "base")
        self.points_at(self.alpha, "configs/alpha")
        self.points_at(self.beta, "configs/beta/beta.conf")
        self.assert_no_backups()


class TestStylePackages(Case):
    def test_extra_packages_come_with_the_pack_and_stay_after_switching(self) -> None:
        self.dark('[packages.alpha]\npacman = ["dark-alpha"]\n[packages.gamma]\npacman = ["dark-gamma"]\n')
        self.apply("alpha", "--style", "dark")
        self.assertTrue(self.installed("dark-alpha"))
        self.assertFalse(self.installed("dark-gamma"), "gamma is not selected")
        self.forget_calls()
        self.apply("--style", "base")
        self.assertTrue(self.installed("dark-alpha"))
        self.assertEqual([c for c in self.sb.calls_of("pacman") if c[1].startswith("-R")], [])

    def test_switching_installs_extras_of_installed_packs_not_named(self) -> None:
        self.dark('[packages.beta]\npacman = ["dark-beta"]\n')
        self.apply("beta")
        self.assertFalse(self.installed("dark-beta"))
        self.apply("alpha", "--style", "dark")
        self.assertTrue(self.installed("dark-beta"))

    def test_aur_extras_are_installed_with_the_aur_helper(self) -> None:
        self.dark('[packages.alpha]\naur = ["dark-aur"]\n')
        self.apply("alpha", "--style", "dark", "--aur")
        self.assertTrue(any("dark-aur" in c for c in self.sb.calls_of("yay")))


class TestStyleErrors(Case):
    def setUp(self) -> None:
        super().setUp()
        self.apply("alpha", "beta")

    def test_unknown_style(self) -> None:
        self.refused("--style", "nosuchstyle", names=("nosuchstyle",))

    def test_dangling_symlink(self) -> None:
        self.style("bad")
        self.symlink("styles/bad/alpha/dangling.conf", "../../../configs/alpha/gone")
        self.refused("--style", "bad", names=("dangling.conf",))

    def test_symlink_leaving_the_repo(self) -> None:
        outside = self.sb.tmp / "outside.conf"
        outside.write_text("secret\n")
        self.style("bad")
        self.symlink("styles/bad/alpha/escape.conf", str(outside))
        self.refused("--style", "bad", names=("escape.conf",))

    def test_relative_folder_symlink_leaving_the_repo(self) -> None:
        (self.sb.tmp / "elsewhere").mkdir()
        self.style("bad")
        self.symlink("styles/bad/alpha", "../../../elsewhere")
        self.refused("--style", "bad", names=("styles/bad/alpha",))

    def test_packages_for_an_unknown_pack(self) -> None:
        self.style("bad", toml='[packages.nosuchpack]\npacman = ["x"]\n')
        self.refused("--style", "bad", names=("nosuchpack",))

    def test_style_folder_named_base(self) -> None:
        self.style("base", {"alpha/a.conf": "a\n"})
        self.refused(names=("styles/base",))

    def test_broken_style_does_not_block_the_way_back(self) -> None:
        self.dark()
        self.apply("--style", "dark")
        self.symlink("styles/dark/alpha/dangling.conf", "../../../configs/alpha/gone")
        self.refused(names=("dangling.conf",))
        self.assertIn("dangling.conf", self.sb.run("docs", "--check").err)
        self.assertIn("broken: ", self.sb.run("list", "styles").out)
        self.apply("--style", "base")
        self.points_at(self.alpha, "configs/alpha")
        self.points_at(self.beta, "configs/beta/beta.conf")

    def test_remembered_style_that_was_deleted(self) -> None:
        self.dark()
        self.apply("--style", "dark")
        shutil.rmtree(self.repo / "styles/dark")
        self.refused(names=("dark", "--style"))
        self.apply("--style", "base")
        self.points_at(self.alpha, "configs/alpha")
        self.points_at(self.beta, "configs/beta/beta.conf")
        self.assertEqual(self.sb.run("plan", "alpha").code, 0)
        self.assert_no_backups()


class TestUnusedFolder(Case):
    def test_folder_replacing_no_config_warns_in_plan(self) -> None:
        self.style("dark", {"alpah/typo.conf": "t\n"})
        res = self.sb.run("plan", "alpha", "--style", "dark")
        self.assertEqual(res.code, 2, res.out + res.err)
        lines = [line for line in (res.out + res.err).splitlines() if "alpah" in line]
        self.assertTrue(lines, res.out + res.err)
        self.assertIn("warn", (res.out + res.err).lower())
        self.apply("alpha", "--style", "dark")

    def test_folder_of_an_unselected_pack_does_not_warn(self) -> None:
        self.dark()
        res = self.sb.run("plan", "alpha", "--style", "dark")
        self.assertEqual(res.code, 2, res.out + res.err)
        self.assertNotIn("warn", (res.out + res.err).lower())


class SystemDirCase(Case):
    def setUp(self) -> None:
        super().setUp()
        self.write("configs/sysd/a.conf", "base a\n").chmod(0o755)
        self.write("configs/sysd/sub/deeper/b.conf", "base b\n")
        self.extend("alpha", '[[system_dir]]\nsrc = "configs/sysd"\ndst = "/etc/dots-sysd"\n')
        self.dst = self.sb.root / "etc/dots-sysd"

    def tree(self, base: Path | None = None) -> dict[str, str]:
        """Installed files; every one must be a real 0644 file."""
        base = base or self.dst
        found = {}
        for dirpath, dirnames, filenames in os.walk(base):
            for name in dirnames:
                self.assertFalse((Path(dirpath) / name).is_symlink(), name)
            for name in filenames:
                p = Path(dirpath) / name
                st = p.lstat()
                self.assertTrue(stat.S_ISREG(st.st_mode), name)
                self.assertEqual(stat.S_IMODE(st.st_mode), 0o644, name)
                found[str(p.relative_to(base))] = p.read_text()
        return found


class TestSystemDir(SystemDirCase):
    def test_copies_nested_and_symlinked_sources_as_real_files(self) -> None:
        self.symlink("configs/sysd/shared.conf", "../alpha/alpha.conf")
        self.symlink("configs/sysd/shared-dir", "../qsfull")
        self.apply("alpha")
        self.assertEqual(
            self.tree(),
            {
                "a.conf": "base a\n",
                "sub/deeper/b.conf": "base b\n",
                "shared.conf": (self.repo / "configs/alpha/alpha.conf").read_text(),
                "shared-dir/shell.qml": (self.repo / "configs/qsfull/shell.qml").read_text(),
            },
        )
        self.assertIn("nothing to do", self.apply("alpha"))

    def test_usr_local_destination(self) -> None:
        self.extend("alpha", '[[system_dir]]\nsrc = "configs/sysd"\ndst = "/usr/local/share/dots-sysd"\n')
        self.apply("alpha")
        self.assertEqual(sorted(self.tree(self.sb.root / "usr/local/share/dots-sysd")), ["a.conf", "sub/deeper/b.conf"])

    def test_switching_installs_new_files_and_removes_missing_ones(self) -> None:
        self.style("dark", {"sysd/a.conf": "dark a\n", "sysd/new/c.conf": "dark c\n"})
        self.apply("alpha")
        self.apply("--style", "dark")
        self.assertEqual(self.tree(), {"a.conf": "dark a\n", "new/c.conf": "dark c\n"})
        self.apply("--style", "base")
        self.assertEqual(self.tree(), {"a.conf": "base a\n", "sub/deeper/b.conf": "base b\n"})

    def test_uninstall_removes_every_file(self) -> None:
        self.symlink("configs/sysd/shared.conf", "../alpha/alpha.conf")
        self.style("dark", {"sysd/a.conf": "dark a\n", "sysd/new/c.conf": "dark c\n"})
        self.apply("alpha")
        self.apply("--style", "dark")
        res = self.sb.run("uninstall", "alpha", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertEqual(self.tree(), {})

    def test_when_gates_the_folder(self) -> None:
        self.extend("qsfull", '[[system_dir]]\nsrc = "configs/sysd"\ndst = "/etc/dots-gated"\nwhen = ["battery-thresholds"]\n')
        gated = self.sb.root / "etc/dots-gated"
        self.apply("qsfull")
        self.assertFalse((gated / "a.conf").exists())
        (self.sb.root / "sys/class/power_supply/BAT0/charge_control_end_threshold").write_text("80\n")
        self.apply("qsfull")
        self.assertEqual(sorted(self.tree(gated)), ["a.conf", "sub/deeper/b.conf"])

    def test_symlink_leaving_the_repo_is_refused(self) -> None:
        outside = self.sb.tmp / "shadow"
        outside.write_text("secret\n")
        self.symlink("configs/sysd/leak.conf", str(outside))
        self.apply("gamma")
        self.refused("alpha", names=("leak.conf",))

    def test_destination_outside_the_allowed_prefixes_is_refused(self) -> None:
        for dst in ("/opt/dots-sysd", "/etc/../opt/dots-sysd"):
            with self.subTest(dst=dst):
                p = self.repo / "packs/alpha/pack.toml"
                text = p.read_text()
                p.write_text(text.replace('dst = "/etc/dots-sysd"', f'dst = "{dst}"'))
                self.refused("alpha", names=("packs/alpha/pack.toml", "system_dir"))
                p.write_text(text)


class TestReload(Case):
    def setUp(self) -> None:
        super().setUp()
        self.extend("alpha", '[[reload]]\nprocess = "alphad"\nrun = ["yay", "--reload-alpha"]\n')
        self.extend("beta", '[[reload]]\nprocess = "betad"\nrun = ["yay", "--reload-beta"]\n')

    def reloads(self) -> list[list[str]]:
        return [c for c in self.sb.calls() if c in (RELOAD_ALPHA, RELOAD_BETA)]

    def test_runs_once_after_links_change_and_not_on_a_noop(self) -> None:
        self.extend("alpha", '[[link]]\nsrc = "configs/alpha"\ndst = "~/.config/alpha-two"\n')
        self.process(100, "/usr/bin/alphad")
        self.apply("alpha")
        self.assertEqual(self.reloads(), [RELOAD_ALPHA])
        self.forget_calls()
        self.apply("alpha")
        self.assertEqual(self.reloads(), [])

    def test_not_run_when_the_process_is_not_running(self) -> None:
        self.process(100, "/usr/bin/other")
        self.apply("alpha")
        self.assertEqual(self.reloads(), [])

    def test_only_packs_whose_links_changed_reload(self) -> None:
        self.style("dark", {"beta/beta.conf": "dark beta\n"})
        self.process(100, "/usr/bin/alphad")
        self.process(101, "/usr/bin/betad")
        self.apply("beta")
        self.forget_calls()
        self.apply("--style", "dark")
        self.assertEqual(self.reloads(), [RELOAD_BETA])

    def test_failing_reload_warns_and_apply_succeeds(self) -> None:
        self.process(100, "/usr/bin/alphad")
        self.sb.fail = {"yay"}
        out = self.apply("alpha")
        self.assertEqual(self.reloads(), [RELOAD_ALPHA])
        self.assertIn("warn", out.lower())
        self.points_at(self.alpha, "configs/alpha")


class TestRestart(Case):
    def unit(self, scope: str) -> None:
        unit = self.sb.root / "usr/lib/systemd/user/alpha.service"
        unit.parent.mkdir(parents=True)
        unit.write_text("[Service]\nExecStart=/bin/true\n[Install]\nWantedBy=default.target\n")
        self.extend("alpha", f'[[unit]]\nname = "alpha.service"\nscope = "{scope}"\nrestart = true\n')

    def test_user_unit_is_restarted_after_its_packs_link_changed(self) -> None:
        self.unit("user")
        self.style("dark", {"alpha/dark.conf": "d\n"})
        self.apply("alpha")
        self.forget_calls()
        self.apply("--style", "dark")
        calls = self.sb.calls_of("systemctl")
        self.assertIn(DAEMON_RELOAD, calls)
        self.assertIn(TRY_RESTART, calls)
        self.assertLess(calls.index(DAEMON_RELOAD), calls.index(TRY_RESTART))

    def test_not_restarted_without_a_change_in_its_pack(self) -> None:
        self.unit("user")
        self.style("dark", {"beta/beta.conf": "dark beta\n"})
        self.apply("beta")
        self.forget_calls()
        self.apply()
        self.apply("--style", "dark")
        self.points_at(self.beta, "styles/dark/beta/beta.conf")
        self.assertNotIn(TRY_RESTART, self.sb.calls())

    def test_restart_on_a_system_unit_is_a_manifest_error(self) -> None:
        self.unit("system")
        self.refused("alpha", names=("restart",))


class TestRemovedPack(Case):
    def test_plan_and_doctor_point_to_uninstall_which_removes_the_links(self) -> None:
        self.apply("alpha", "beta")
        shutil.rmtree(self.repo / "packs/beta")
        collections = self.repo / "collections.toml"
        collections.write_text(collections.read_text().replace('packs = ["alpha", "beta"]', 'packs = ["alpha"]'))
        for cmd in ("plan", "doctor"):
            res = self.sb.run(cmd)
            if cmd == "plan":
                self.assertNotEqual(res.code, 1, res.out + res.err)
            self.assertIn("./dots uninstall beta", res.out + res.err, cmd)
        res = self.sb.run("uninstall", "beta", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertFalse(os.path.lexists(self.beta))
        self.assertTrue(self.alpha.is_symlink())
        self.assertNotIn("beta", self.state()["packs"])
        res = self.sb.run("plan")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertNotIn("uninstall beta", res.out + res.err)


class TestMissingHint(Case):
    def hint(self) -> str:
        """Plan lines naming packs, other than the selection header and the pack sections."""
        res = self.sb.run("plan")
        self.assertIn(res.code, (0, 2), res.out + res.err)
        names = ("alpha", "beta", "qsfull", "gamma", "zonly")
        return "\n".join(
            line
            for line in (res.out + res.err).splitlines()
            if not line.startswith(("  ", "packs:", "repo:")) and line not in names and any(n in line for n in names)
        )

    def test_hint_names_default_collection_packs_not_installed(self) -> None:
        self.apply("alpha")
        hint = self.hint()
        for name in ("beta", "qsfull", "gamma", "zonly"):
            self.assertIn(name, hint)

    def test_no_hint_once_all_are_installed(self) -> None:
        self.apply("-c", "all", "--aur")
        self.assertEqual(self.hint(), "")


class TestSmallCollection(Case):
    def test_small_collection_with_a_style_touches_no_other_pack(self) -> None:
        self.dark('[packages.gamma]\npacman = ["dark-gamma"]\n')
        self.write("styles/dark/qsfull/shell.qml", "// dark\n")
        self.apply("-c", "base", "--style", "dark")
        self.points_at(self.alpha, "styles/dark/alpha")
        self.points_at(self.beta, "styles/dark/beta/beta.conf")
        self.assertEqual(sorted(self.state()["packs"]), ["alpha", "beta"])
        self.assertFalse(os.path.lexists(self.qsfull))
        self.assertFalse((self.sb.root / "usr/local/bin/qs-helper").exists())
        for pkg in ("quickshell", "gamma-pkg", "zonly-pkg", "dark-gamma"):
            self.assertFalse(self.installed(pkg), pkg)


class TestLeavingAStyle(Case):
    """Review: what stays behind when a style is left, or a switch is cut short."""

    def test_link_through_a_styles_folder_symlink_does_not_survive_the_style(self) -> None:
        for name in ("dim", "dusk"):
            self.style(name)
            self.symlink(f"styles/{name}/alpha", "../../configs/alpha")
        self.apply("alpha", "--style", "dim")
        self.points_at(self.alpha, "styles/dim/alpha")
        self.apply("--style", "dusk")
        self.points_at(self.alpha, "styles/dusk/alpha")
        self.apply("--style", "base")
        self.points_at(self.alpha, "configs/alpha")
        self.assert_no_backups()

    def test_switch_stopped_in_the_root_phase_still_covers_everything_later(self) -> None:
        self.apply("alpha", "beta")
        self.dark('[packages.alpha]\npacman = ["extra"]\n')
        self.sb.fail = {"pacman"}
        self.assertEqual(self.sb.run("apply", "--yes", "--style", "dark").code, 1)
        self.assertEqual(self.state()["style"], "base")
        self.sb.fail = set()
        self.apply("alpha", "--style", "dark")
        self.points_at(self.beta, "styles/dark/beta/beta.conf")

    def test_switch_interrupted_after_root_still_covers_everything_later(self) -> None:
        self.apply("alpha", "beta")
        self.dark()
        with mock.patch("dots.cli.run_user_phase", side_effect=KeyboardInterrupt):
            self.assertEqual(self.sb.run("apply", "--yes", "--style", "dark").code, 130)
        self.apply("alpha", "--style", "dark")
        self.points_at(self.beta, "styles/dark/beta/beta.conf")

    def test_first_apply_stopped_in_the_root_phase_keeps_the_targets_style(self) -> None:
        self.dark()
        self.target_style("dark")
        self.sb.fail = {"pacman"}
        self.assertEqual(self.sb.run("apply", "--yes", "alpha").code, 1)
        self.sb.fail = set()
        self.apply()
        self.points_at(self.alpha, "styles/dark/alpha")

    def test_user_only_switch_leaves_the_root_part_for_the_next_apply(self) -> None:
        self.write("configs/greet/a.conf", "base\n")
        self.extend("alpha", '[[system_dir]]\nsrc = "configs/greet"\ndst = "/usr/local/share/greet"\n')
        self.apply("alpha")
        self.dark()
        self.write("styles/dark/greet/a.conf", "dark\n")
        copy = self.sb.root / "usr/local/share/greet/a.conf"
        self.apply("--style", "dark", "--user-only")
        self.points_at(self.alpha, "styles/dark/alpha")
        self.assertEqual(copy.read_text(), "base\n")
        self.apply()
        self.assertEqual(copy.read_text(), "dark\n")

    def test_repo_without_the_style_is_refused(self) -> None:
        self.dark()
        other = self.sb.tmp / "other"
        shutil.copytree(self.repo / "configs", other / "configs")
        res = self.sb.run("plan", "alpha", "--style", "dark", "--repo", str(other))
        self.assertEqual(res.code, 1)
        self.assertIn("'dark'", res.err)


class TestBrokenStylesOnlyBlockThemselves(Case):
    def test_base_works_beside_every_kind_of_broken_style(self) -> None:
        self.style("latin")
        (self.repo / "styles/latin/style.toml").write_bytes(b'description = "\xff"\n')
        self.write("styles/_shared/x.conf")
        self.write("styles/empty/alpha/x.conf")
        self.target_style("deleted")
        (self.sb.tmp / "away").mkdir()
        (self.sb.tmp / "away/style.toml").write_text("")
        self.symlink("styles/away", str(self.sb.tmp / "away"))
        self.apply("alpha", "--style", "base")
        problems = self.sb.run("docs", "--check").err
        for name in ("latin", "_shared", "empty", "deleted", "away"):
            self.assertIn(name, problems)
        for name in ("latin", "_shared", "empty", "away"):
            self.assertEqual(self.sb.run("plan", "--style", name).code, 1)


class TestSystemDirReview(Case):
    def setUp(self) -> None:
        super().setUp()
        self.write("configs/greet/a.conf", "base\n")
        self.extend("alpha", '[[system_dir]]\nsrc = "configs/greet"\ndst = "/usr/local/share/greet"\n')
        self.dst = self.sb.root / "usr/local/share/greet"

    def test_file_in_one_style_and_folder_in_another_is_refused(self) -> None:
        self.write("styles/one/style.toml", "")
        self.write("styles/one/greet/a.conf/inner", "x\n")
        self.apply("alpha")
        self.refused("--style", "one", names=("/usr/local/share/greet/a.conf",))

    def test_unfinished_style_does_not_disable_the_active_one(self) -> None:
        self.style("dark", {"greet/w/inner": "x\n"})
        self.apply("alpha", "--style", "dark")
        self.style("bright", {"greet/w": "x\n"})
        self.assertEqual(self.sb.run("doctor").code, 0)

    def test_file_that_becomes_a_folder_in_the_repo(self) -> None:
        self.apply("alpha")
        (self.repo / "configs/greet/a.conf").unlink()
        self.write("configs/greet/a.conf/inner", "new\n")
        self.apply("alpha")
        self.assertEqual((self.dst / "a.conf/inner").read_text(), "new\n")

    def test_hidden_files_are_refused_but_uninstall_still_works(self) -> None:
        self.apply("alpha")
        self.write("configs/greet/.env", "SECRET=1\n")
        self.refused("alpha", names=(".env",))
        self.assertEqual(self.sb.run("uninstall", "alpha", "--yes").code, 0)
        self.assertFalse((self.dst / "a.conf").exists())

    def test_link_target_name_cannot_forge_plan_lines(self) -> None:
        self.apply("alpha")
        self.write("configs/x\n  = file harmless")
        self.symlink("configs/greet/b.conf", "../x\n  = file harmless")
        res = self.sb.run("plan", "alpha")
        self.assertEqual(res.code, 1)
        self.assertNotIn("\n  = file harmless", res.out + res.err)

    def test_system_file_through_a_nested_symlink_out_of_the_repo(self) -> None:
        secret = self.sb.tmp / "outside/key"
        secret.parent.mkdir()
        secret.write_text("secret\n")
        self.write("configs/sf/sub/key", "fine\n")
        self.write("configs/alt/keep")
        self.symlink("configs/alt/sub", str(secret.parent))
        self.style("x")
        self.symlink("styles/x/sf", "../../configs/alt")
        self.extend("alpha", '[[system_file]]\nsrc = "configs/sf/sub/key"\ndst = "/etc/key"\n')
        self.apply("alpha")
        self.refused("--style", "x", names=("out of the repo",))
        self.assertEqual((self.sb.root / "etc/key").read_text(), "fine\n")


class TestReloadReview(Case):
    def test_plan_shows_the_commands_that_will_run(self) -> None:
        self.extend("alpha", '[[reload]]\nprocess = "alphad"\nrun = ["pkaction", "--reload-alpha"]\n')
        self.process(50, "/usr/bin/alphad")
        self.assertIn("then: pkaction --reload-alpha", self.sb.run("plan", "alpha").out)
        self.apply("alpha")
        self.assertNotIn("then:", self.sb.run("plan", "alpha").out)

    def test_odd_output_and_unrunnable_commands_are_only_failures(self) -> None:
        tools = self.sb.tmp / "tools"
        tools.mkdir()
        (tools / "noisy").write_text("#!/bin/sh\nprintf '\\377\\n' >&2\nexit 1\n")
        (tools / "garbage").write_bytes(b"\x00\x01")
        for t in tools.iterdir():
            t.chmod(0o755)
        ctx = Ctx(self.repo, self.repo, self.sb.home, self.sb.root, self.sb.state, tools)
        for name in ("noisy", "garbage"):
            self.assertFalse(try_command(ctx, (name,), 5)[0])


if __name__ == "__main__":
    unittest.main()
