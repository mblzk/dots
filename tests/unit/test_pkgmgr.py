import unittest

from dots.model import Ctx
from dots.pkgmgr import PackageDb
from tests.helpers import BIN, Sandbox


class TestDpkgStatus(unittest.TestCase):
    def test_held_and_installed_packages_count_removed_do_not(self) -> None:
        sb = Sandbox(self, os_id="debian")
        (sb.root / "var/lib/dpkg/status").write_text(
            "Package: vim\nStatus: install ok installed\nProvides: editor\n\n"
            "Package: zsh\nStatus: hold ok installed\n\n"
            "Package: nano\nStatus: deinstall ok config-files\n\n"
        )
        db = PackageDb(Ctx(sb.repo, sb.repo, sb.home, sb.root, sb.state, BIN))
        self.assertEqual(db.apt, {"vim", "editor", "zsh"})


if __name__ == "__main__":
    unittest.main()
