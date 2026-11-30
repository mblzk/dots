"""Plan the real packs/ of this checkout against fake machines."""

import os
import shutil
import subprocess
import unittest

from dots.validate import load_repo
from tests.helpers import BIN, REPO_ROOT, Sandbox

CONFIG_LINKS = ["anyrun", "dunst", "hypr", "kitty", "nvim", "quickshell", "ranger", "swaylock"]
DEBIAN_SKIPS = ["hyprland", "anyrun", "dunst", "quickshell", "swaylock"]


def all_arch_packages() -> list[str]:
    repo = load_repo(REPO_ROOT)
    out = []
    for p in repo.packs.values():
        for m in ("pacman", "aur"):
            out += (p.packages or {}).get(m, ())
    return out


class TestArchLaptop(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self, repo=None)

    def link_all(self, base) -> None:
        cfg = self.sb.home / ".config"
        cfg.mkdir(exist_ok=True)
        for name in CONFIG_LINKS:
            (cfg / name).symlink_to(base / "configs" / name)

    def test_fresh_machine_plan(self) -> None:
        res = self.sb.run("plan")
        self.assertEqual(res.code, 2, res.out + res.err)
        self.assertIn("target: arch-laptop (detected)", res.out)
        self.assertIn("(default collection desktop)", res.out)
        for name in CONFIG_LINKS:
            self.assertIn(f"+ link ~/.config/{name} -> configs/{name}", res.out)
        self.assertIn("+ aur light  (needs apply --aur)", res.out)
        self.assertIn("+ aur anyrun-git  (needs apply --aur)", res.out)
        self.assertNotIn("error:", res.out)

    def test_existing_setup_is_adopted_then_plan_is_clean(self) -> None:
        self.link_all(REPO_ROOT)
        for pkg in all_arch_packages():
            self.sb.install_pkg(pkg)
        res = self.sb.run("plan")
        # Packs may declare things a configured machine lacks (system files, units,
        # groups); those are creates. Nothing existing may be replaced or removed.
        self.assertIn(res.code, (0, 2), res.out)
        self.assertIn("0 to replace", res.out)
        self.assertIn("0 to remove", res.out)
        for name in CONFIG_LINKS:
            self.assertIn(f"= link ~/.config/{name} -> configs/{name}  (adopt)", res.out)
        self.assertEqual(self.sb.run("apply", "--yes").code, 0)
        res = self.sb.run("plan")
        self.assertEqual(res.code, 0)
        self.assertIn("0 to adopt", res.out)
        before = len(self.sb.calls())
        self.assertIn("nothing to do", self.sb.run("apply", "--yes").out)
        self.assertEqual(self.sb.calls()[before:], [], "a clean second apply runs nothing")

    def test_repo_override_evaluates_links_against_another_checkout(self) -> None:
        main = self.sb.tmp / "main-checkout"
        shutil.copytree(REPO_ROOT / "configs", main / "configs", symlinks=True)
        self.link_all(main)
        res = self.sb.run("plan", "--repo", str(main))
        self.assertIn(f"repo:   {main}", res.out)
        for name in CONFIG_LINKS:
            self.assertIn(f"= link ~/.config/{name} -> configs/{name}  (adopt)", res.out)
        self.assertFalse(self.sb.state.exists())
        res = self.sb.run("plan")
        self.assertEqual(res.code, 1, "without --repo the links point into another checkout")
        self.assertIn(f"your links point into another checkout ({main})", res.err)
        self.assertFalse(self.sb.state.exists())


class TestDebianServer(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self, repo=None, os_id="debian", battery=False)

    def test_default_server_collection(self) -> None:
        res = self.sb.run("plan")
        self.assertEqual(res.code, 2, res.out + res.err)
        self.assertIn("target: debian-server (detected)", res.out)
        self.assertIn("packs:  nvim ranger zsh (default collection server)", res.out)
        for pkg in ("neovim", "ranger", "zsh"):
            self.assertIn(f"+ apt {pkg}", res.out)
        self.assertNotIn("pacman", res.out)

    def test_desktop_collection_reports_debian_skips(self) -> None:
        res = self.sb.run("plan", "-c", "desktop")
        self.assertEqual(res.code, 2, res.out + res.err)
        for pack in DEBIAN_SKIPS:
            self.assertIn(f"warning: skip {pack}: not packaged for debian-server", res.out)
        self.assertIn("+ apt kitty", res.out)
        self.assertIn("+ link ~/.config/kitty -> configs/kitty", res.out)
        self.assertNotIn("~/.config/hypr", res.out)

    def test_explicit_unsupported_pack_is_an_error(self) -> None:
        res = self.sb.run("plan", "hyprland")
        self.assertEqual(res.code, 1)
        self.assertIn("pack 'hyprland' is not packaged for debian-server", res.err)

    def test_apply_with_apt(self) -> None:
        self.assertEqual(self.sb.run("apply", "--yes").code, 0)
        self.assertEqual(self.sb.calls_of("apt-get")[1][-4:], ["--", "neovim", "ranger", "zsh"])
        self.assertEqual(self.sb.run("plan").code, 0)


class TestShim(unittest.TestCase):
    def run_shim(self, *argv: str, env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
        return subprocess.run(["bash", str(REPO_ROOT / "dots"), *argv], capture_output=True, text=True, env=env, cwd="/")

    def test_syntax_and_list(self) -> None:
        self.assertEqual(subprocess.run(["bash", "-n", str(REPO_ROOT / "dots")]).returncode, 0)
        res = self.run_shim("list", "collections")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("desktop: nvim kitty ranger zsh hyprland anyrun dunst quickshell swaylock", res.stdout)

    def test_plan_through_shim_with_fake_root(self) -> None:
        sb = Sandbox(self, repo=None)
        res = self.run_shim("plan", *sb.args(), env=sb.env())
        self.assertEqual(res.returncode, 2, res.stderr)
        self.assertIn("+ link ~/.config/nvim -> configs/nvim", res.stdout)
        self.assertFalse(sb.state.exists())

    def test_fake_root_without_bin_dir_is_refused(self) -> None:
        sb = Sandbox(self, repo=None)
        env = {k: v for k, v in sb.env().items() if k != "DOTS_BIN_DIR"}
        res = self.run_shim("apply", "--yes", *sb.args(), env=env)
        self.assertEqual(res.returncode, 1)
        self.assertIn("needs DOTS_BIN_DIR", res.stderr)
        self.assertEqual(os.listdir(sb.home), [])

    def test_bin_dir_is_where_stubs_live(self) -> None:
        self.assertTrue(os.access(BIN / "pacman", os.X_OK))


if __name__ == "__main__":
    unittest.main()
