import unittest

from dots.model import Ctx, DotsError
from dots.probes import Prober, os_ids
from dots.target import detect, get_target, resolve_pack, resolve_selection, select
from dots.validate import load_repo
from tests.helpers import BIN, Sandbox


def make(sb: Sandbox) -> tuple:
    repo = load_repo(sb.repo)
    ctx = Ctx(manifest_root=sb.repo, repo=sb.repo, home=sb.home, root=sb.root, state_dir=sb.state, bin_dir=BIN)
    return repo, ctx, Prober(repo, ctx)


class TestOsRelease(unittest.TestCase):
    """Bug 1: install.sh sourced /etc/os-release and only looked at ID_LIKE."""

    def test_os_release_is_parsed_not_executed(self) -> None:
        sb = Sandbox(self)
        marker = sb.tmp / "pwned"
        (sb.root / "etc/os-release").write_text(f'ID=arch\nNAME="$(touch {marker})"\n`touch {marker}`\n')
        repo, ctx, prober = make(sb)
        self.assertEqual(os_ids(ctx), ["arch"])
        self.assertEqual(detect(repo, prober).id, "arch-laptop")
        self.assertFalse(marker.exists())

    def test_id_like_list_is_split(self) -> None:
        sb = Sandbox(self, battery=False)
        (sb.root / "etc/os-release").write_text('ID=ubuntu\nID_LIKE="ubuntu debian"\n')
        repo, ctx, prober = make(sb)
        self.assertEqual(os_ids(ctx), ["ubuntu", "debian"])
        self.assertEqual(detect(repo, prober).id, "debian-server")

    def test_pinned_probe_values_do_not_affect_detection(self) -> None:
        sb = Sandbox(self)
        (sb.repo / "targets/arch-desktop.toml").write_text(
            'id = "arch-desktop"\ninherits = "arch"\n\n[expect]\nos_id = ["arch"]\nprobes = ["!has-battery"]\n\n'
            "[probe_values]\nhas-battery = false\n"
        )
        repo, ctx, prober = make(sb)
        self.assertEqual(detect(repo, prober).id, "arch-laptop")
        (sb.root / "sys/class/power_supply/BAT0").rmdir()
        repo, ctx, prober = make(sb)
        self.assertEqual(detect(repo, prober).id, "arch-desktop")

    def test_detection_needs_exactly_one_match(self) -> None:
        sb = Sandbox(self, battery=False)
        repo, ctx, prober = make(sb)
        with self.assertRaisesRegex(DotsError, "cannot auto-detect"):
            detect(repo, prober)


class TestResolution(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self)
        self.repo, self.ctx, self.prober = make(self.sb)

    def test_abstract_target_cannot_be_used(self) -> None:
        with self.assertRaisesRegex(DotsError, "abstract"):
            get_target(self.repo, "arch")

    def test_packages_concatenate_over_managers(self) -> None:
        res = resolve_pack(self.repo.packs["beta"], get_target(self.repo, "arch-laptop"), self.prober)
        self.assertEqual(res.packages, [("pacman", "beta-pkg"), ("aur", "beta-aur")])

    def test_missing_manager_key_means_unsupported(self) -> None:
        res = resolve_pack(self.repo.packs["gamma"], get_target(self.repo, "debian-server"), self.prober)
        self.assertFalse(res.supported)
        self.assertIn("not packaged for debian-server", res.reason)

    def test_empty_list_means_nothing_to_install(self) -> None:
        res = resolve_pack(self.repo.packs["beta"], get_target(self.repo, "debian-server"), self.prober)
        self.assertTrue(res.supported)
        self.assertEqual(res.packages, [])

    def test_override_marks_unsupported(self) -> None:
        res = resolve_pack(self.repo.packs["qsfull"], get_target(self.repo, "debian-server"), self.prober)
        self.assertFalse(res.supported)
        self.assertIn("no Wayland session", res.reason)

    def test_when_gates_items_by_probe(self) -> None:
        target = get_target(self.repo, "arch-laptop")
        res = resolve_pack(self.repo.packs["qsfull"], target, self.prober)
        self.assertEqual(len(res.system_files), 2)
        self.assertEqual(res.units, [])
        self.assertEqual(len(res.gated), 2)
        (self.sb.root / "sys/class/power_supply/BAT0/charge_control_end_threshold").write_text("80\n")
        res = resolve_pack(self.repo.packs["qsfull"], target, Prober(self.repo, self.ctx))
        self.assertEqual(len(res.system_files), 3)
        self.assertEqual(len(res.units), 1)

    def test_explicit_unsupported_is_error_collection_is_warning(self) -> None:
        target = get_target(self.repo, "debian-server")
        with self.assertRaisesRegex(DotsError, "pack 'gamma'"):
            resolve_selection(self.repo, select(self.repo, ["gamma"], []), target, self.prober)
        packs, warnings = resolve_selection(self.repo, select(self.repo, [], ["all"]), target, self.prober)
        self.assertEqual([p.name for p in packs], ["alpha", "beta", "zonly"])
        self.assertEqual(len(warnings), 2)
        self.assertTrue(any("skip gamma" in w for w in warnings))
        self.assertTrue(any("skip qsfull" in w for w in warnings))

    def test_requires_are_pulled_in_first(self) -> None:
        packs, _ = resolve_selection(self.repo, select(self.repo, ["beta"], []), get_target(self.repo, "arch-laptop"), self.prober)
        self.assertEqual([p.name for p in packs], ["alpha", "beta"])


if __name__ == "__main__":
    unittest.main()
