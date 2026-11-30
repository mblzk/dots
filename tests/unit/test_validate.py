import shutil
import tempfile
import unittest
from pathlib import Path

from dots.model import ManifestError
from dots.validate import expand_collection, load_repo
from tests.helpers import FIXTURE


class ManifestCase(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="dots-validate-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.repo = self.tmp / "repo"
        shutil.copytree(FIXTURE, self.repo)

    def pack_toml(self, name: str) -> Path:
        return self.repo / "packs" / name / "pack.toml"

    def append(self, name: str, text: str) -> None:
        with self.pack_toml(name).open("a") as fh:
            fh.write("\n" + text + "\n")

    def replace(self, name: str, old: str, new: str) -> None:
        p = self.pack_toml(name)
        text = p.read_text()
        self.assertIn(old, text)
        p.write_text(text.replace(old, new))

    def assertRejected(self, fragment: str) -> None:
        with self.assertRaises(ManifestError) as cm:
            load_repo(self.repo)
        self.assertIn(fragment, str(cm.exception))


class TestLoad(ManifestCase):
    def test_fixture_loads(self) -> None:
        repo = load_repo(self.repo)
        self.assertEqual(sorted(repo.packs), ["alpha", "beta", "gamma", "qsfull", "zonly"])
        self.assertEqual(expand_collection(repo, "all"), ["alpha", "beta", "qsfull", "gamma", "zonly"])
        laptop = repo.targets["arch-laptop"]
        self.assertEqual(laptop.managers, ("pacman", "aur"))
        self.assertEqual(laptop.default_collection, "all")
        self.assertEqual(laptop.lineage, ("arch-laptop", "arch"))
        self.assertEqual(repo.targets["debian-server"].probe_values, {"has-battery": False})

    def test_full_schema_pack_parses_every_section(self) -> None:
        qs = load_repo(self.repo).packs["qsfull"]
        self.assertEqual([s.mode for s in qs.system_files], [0o755, 0o644, 0o644])
        self.assertEqual(qs.system_files[2].when, ("battery-thresholds",))
        self.assertEqual(qs.units[0].name, "qs-charge-limit.service")
        self.assertTrue(qs.units[0].now)
        self.assertEqual({r.kind for r in qs.replaces}, {"xdg_autostart", "config_line"})
        self.assertEqual(next(r for r in qs.replaces if r.kind == "config_line").severity, "error")
        self.assertEqual(qs.probes["battery-thresholds"].check, "glob_exists")
        self.assertEqual({c.spec.check for c in qs.doctor}, {"file_contains", "command", "process_absent", "process_running"})
        self.assertEqual([g.name for g in qs.groups], ["systemd-journal"])
        self.assertEqual(qs.overrides["debian-server"].unsupported, "no Wayland session on servers")

    def test_unknown_key_is_an_error(self) -> None:
        self.append("alpha", "colour = 'red'")
        self.assertRejected("unknown key(s): colour")

    def test_unknown_key_in_nested_table(self) -> None:
        self.replace("alpha", 'dst = "~/.config/alpha"', 'dst = "~/.config/alpha"\nmode = "0644"')
        self.assertRejected("unknown key(s): mode")

    def test_schema_must_match(self) -> None:
        self.replace("alpha", "schema = 1", "schema = 2")
        self.assertRejected("unsupported schema")


class TestNoExpansion(ManifestCase):
    """Bug 2: install.sh ran `eval echo` on confTgtPath and `eval`/`bash -c` on package names."""

    def test_shell_expansion_in_dst_is_rejected(self) -> None:
        for bad in ("$HOME/.config/alpha", "~/$(touch pwned)", "~/.config/`id`", "~/a b"):
            with self.subTest(dst=bad):
                shutil.copy(FIXTURE / "packs/alpha/pack.toml", self.pack_toml("alpha"))
                self.replace("alpha", 'dst = "~/.config/alpha"', f'dst = "{bad}"')
                self.assertRejected("invalid path")
        self.assertFalse((self.repo / "pwned").exists())

    def test_package_names_cannot_carry_shell(self) -> None:
        for bad in ("alpha; rm -rf /", "$(id)", "-rns", "Alpha"):
            with self.subTest(pkg=bad):
                shutil.copy(FIXTURE / "packs/alpha/pack.toml", self.pack_toml("alpha"))
                self.replace("alpha", '"alpha-pkg"', f'"{bad}"')
                self.assertRejected("invalid value")

    def test_trailing_newline_is_rejected(self) -> None:
        self.replace("alpha", 'dst = "~/.config/alpha"', 'dst = "~/.config/alpha\\n"')
        self.assertRejected("invalid path")
        shutil.copy(FIXTURE / "packs/alpha/pack.toml", self.pack_toml("alpha"))
        self.replace("alpha", '"alpha-pkg"', '"alpha-pkg\\n"')
        self.assertRejected("invalid value")

    def test_tilde_only_as_prefix(self) -> None:
        self.replace("alpha", 'dst = "~/.config/alpha"', 'dst = "~root/.config/alpha"')
        self.assertRejected("'~/' is only allowed as a prefix")


class TestPaths(ManifestCase):
    def test_src_must_stay_inside_repo(self) -> None:
        self.replace("alpha", 'src = "configs/alpha"', 'src = "configs/../../outside"')
        self.assertRejected("must be normalised")

    def test_src_symlink_escaping_repo(self) -> None:
        (self.repo / "configs/escape").symlink_to("/etc")
        self.replace("alpha", 'src = "configs/alpha"', 'src = "configs/escape"')
        self.assertRejected("leaves the repo")

    def test_src_must_exist(self) -> None:
        self.replace("alpha", 'src = "configs/alpha"', 'src = "configs/nope"')
        self.assertRejected("does not exist")

    def test_link_dst_must_be_in_home(self) -> None:
        self.replace("alpha", 'dst = "~/.config/alpha"', 'dst = "/etc/alpha"')
        self.assertRejected("below '~/'")

    def test_system_file_dst_prefix(self) -> None:
        self.replace("qsfull", 'dst = "/usr/local/bin/qs-helper"', 'dst = "/usr/bin/qs-helper"')
        self.assertRejected("dst must be a file below one of")

    def test_world_writable_mode_refused(self) -> None:
        self.replace("qsfull", 'mode = "0755"', 'mode = "0777"')
        self.assertRejected("group/other-writable")

    def test_duplicate_dst_across_packs(self) -> None:
        self.replace("beta", 'dst = "~/.beta.conf"', 'dst = "~/.config/alpha"')
        self.assertRejected("declared by both 'alpha' and 'beta'")


class TestReferences(ManifestCase):
    def test_unknown_probe_in_when(self) -> None:
        self.replace("qsfull", 'when = ["battery-thresholds"]\n\n[[unit]]', 'when = ["nope"]\n\n[[unit]]')
        self.assertRejected("unknown probe 'nope'")

    def test_unknown_required_pack(self) -> None:
        self.replace("beta", 'requires = ["alpha"]', 'requires = ["ghost"]')
        self.assertRejected("requires unknown pack 'ghost'")

    def test_unknown_override_target(self) -> None:
        self.append("alpha", "[target.windows]\nunsupported = true")
        self.assertRejected("target.windows: unknown target")

    def test_collection_cycle(self) -> None:
        p = self.repo / "collections.toml"
        p.write_text(p.read_text().replace('[collections.base]\n', '[collections.base]\ninclude = ["all"]\n'))
        self.assertRejected("include cycle")

    def test_inheritance_cycle(self) -> None:
        p = self.repo / "targets/arch.toml"
        p.write_text(p.read_text() + 'inherits = "arch-laptop"\n')
        self.assertRejected("inheritance cycle")

    def test_group_name_is_validated(self) -> None:
        self.replace("qsfull", 'name = "systemd-journal"', 'name = "Bad Group"')
        self.assertRejected("invalid value 'Bad Group'")

    def test_check_arguments_must_match_the_check(self) -> None:
        self.replace("qsfull", 'check = "process_running"\nprocess = "qs"', 'check = "process_running"\nprocess = "qs"\npath = "/x"')
        self.assertRejected("not used by check 'process_running'")


if __name__ == "__main__":
    unittest.main()
