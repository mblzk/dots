"""unit_enabled reads the symlinks systemctl enable leaves behind."""

import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from dots.observe import unit_enabled


class TestUnitEnabled(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(prefix="dots-test-")
        self.addCleanup(tmp.cleanup)
        self.units = Path(tmp.name) / "etc/systemd/system"
        self.units.mkdir(parents=True)
        self.ctx = SimpleNamespace(on_root=lambda p: Path(tmp.name) / p.lstrip("/"))

    def link(self, name: str, target: str) -> None:
        path = self.units / name
        path.parent.mkdir(exist_ok=True)
        path.symlink_to(target)

    def enabled(self, unit: str) -> bool:
        return unit_enabled(unit, "system", self.ctx)

    def test_wants(self) -> None:
        self.assertFalse(self.enabled("a.service"))
        self.link("multi-user.target.wants/a.service", "/usr/lib/systemd/system/a.service")
        self.assertTrue(self.enabled("a.service"))

    def test_alias(self) -> None:
        self.link("display-manager.service", "/usr/lib/systemd/system/greetd.service")
        self.assertTrue(self.enabled("greetd.service"))
        self.assertFalse(self.enabled("gdm.service"))

    def test_linked_or_masked_is_not_enabled(self) -> None:
        self.link("a.service", "/home/me/a.service")
        self.link("b.service", "/dev/null")
        self.assertFalse(self.enabled("a.service"))
        self.assertFalse(self.enabled("b.service"))


if __name__ == "__main__":
    unittest.main()
