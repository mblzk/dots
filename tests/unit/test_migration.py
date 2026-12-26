"""One-off proof that every entry of the deleted config.json has a home in packs/."""

import json
import unittest

from dots.validate import expand_collection, load_repo
from tests.helpers import REPO_ROOT

# config.json as of master 55beae9, verbatim.
OLD_CONFIG = r"""
{
	"collections": {
		"minimal": ["nvim", "kitty", "ranger"],
		"archgraphical": ["nvim", "kitty", "zsh", "ranger", "hyprland", "anyrun", "dunst", "quickshell", "swaylock"],
		"deps": ["swayidle", "slurp"]
	},
	"packages": {
		"nvim": {"confSrcPath": "configs/nvim", "confTgtPath": "$HOME/.config/nvim", "pkgMgrName": "neovim"},
		"kitty": {"confSrcPath": "configs/kitty", "confTgtPath": "$HOME/.config/kitty", "pkgMgrName": "kitty"},
		"zsh": {"pkgMgrName": "zsh"},
		"ranger": {"confSrcPath": "configs/ranger", "confTgtPath": "$HOME/.config/ranger", "pkgMgrName": "ranger"},
		"hyprland": {"confSrcPath": "configs/hypr", "confTgtPath": "$HOME/.config/hypr", "pkgMgrName": "hyprland"},
		"anyrun": {"confSrcPath": "configs/anyrun", "confTgtPath": "$HOME/.config/anyrun", "pkgMgrName": "anyrun"},
		"dunst": {"confSrcPath": "configs/dunst", "confTgtPath": "$HOME/.config/dunst", "pkgMgrName": "dunst"},
		"quickshell": {"confSrcPath": "configs/quickshell", "confTgtPath": "$HOME/.config/quickshell", "pkgMgrName": "quickshell"},
		"swaylock": {"confSrcPath": "configs/swaylock", "confTgtPath": "$HOME/.config/swaylock", "pkgMgrName": "swaylock"},
		"swayidle": {"pkgMgrName": "swayidle"},
		"slurp": {"pkgMgrName": "slurp"}
	}
}
"""

# Deliberate changes, each agreed with the user.
FOLDED_INTO = {"swayidle": "hyprland", "slurp": "hyprland"}
RENAMED_COLLECTIONS = {"archgraphical": "desktop"}
FIXED_PACKAGES = {"anyrun": ("aur", "anyrun-git")}  # there is no "anyrun" in the Arch repos
GAINED_CONFIG = {"zsh"}
NEW_PACKS = {"git", "greetd"}
RETIRED = {"dunst"}  # Quickshell shows notifications


class TestMigration(unittest.TestCase):
    def setUp(self) -> None:
        self.old = json.loads(OLD_CONFIG)
        self.repo = load_repo(REPO_ROOT)

    def test_config_json_is_gone_and_install_sh_is_a_stub(self) -> None:
        self.assertFalse((REPO_ROOT / "config.json").exists())
        self.assertIn("use ./dots (see README)", (REPO_ROOT / "install.sh").read_text())

    def test_every_old_package_entry_has_a_pack(self) -> None:
        for name, entry in self.old["packages"].items():
            if name in RETIRED:
                self.assertNotIn(name, self.repo.packs)
                continue
            with self.subTest(entry=name):
                pack = self.repo.packs[FOLDED_INTO.get(name, name)]
                packages = pack.packages or {}
                manager, pkg = FIXED_PACKAGES.get(name, ("pacman", entry["pkgMgrName"]))
                self.assertIn(pkg, packages.get(manager, ()))
                if "confSrcPath" in entry:
                    dst = entry["confTgtPath"].replace("$HOME/", "~/")
                    self.assertIn((entry["confSrcPath"], dst), [(ln.src, ln.dst) for ln in pack.links])
                elif name not in FOLDED_INTO and name not in GAINED_CONFIG:
                    self.assertEqual(pack.links, (), "install-only stays install-only")

    def test_every_old_collection_maps(self) -> None:
        for name, members in self.old["collections"].items():
            with self.subTest(collection=name):
                if name == "deps":
                    hypr = self.repo.packs["hyprland"].packages or {}
                    self.assertTrue(set(members) <= set(hypr["pacman"]))
                    self.assertNotIn("deps", self.repo.collections)
                    continue
                new = expand_collection(self.repo, RENAMED_COLLECTIONS.get(name, name))
                self.assertEqual(sorted(set(new) - NEW_PACKS), sorted(set(members) - RETIRED))

    def test_hyprland_runtime_dependencies(self) -> None:
        pk = self.repo.packs["hyprland"].packages or {}
        for dep in ("hyprpaper", "swayidle", "slurp", "grim", "wl-clipboard", "libnotify", "alsa-utils", "easyeffects", "network-manager-applet", "brightnessctl"):
            self.assertIn(dep, pk["pacman"])
        self.assertNotIn("aur", pk, "nothing the desktop needs comes from the AUR")


if __name__ == "__main__":
    unittest.main()
