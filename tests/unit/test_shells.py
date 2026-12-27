"""What the desktop shell and login screen of base and of every style must have."""

import re
import unittest
from pathlib import Path

from tests.helpers import REPO_ROOT

CONFIGS = REPO_ROOT / "configs"


def variants(name: str) -> list[Path]:
    return [CONFIGS / name, *sorted(REPO_ROOT.glob(f"styles/*/{name}"))]


def qml(folder: Path) -> str:
    """The shell's own files; services/ is shared and has its own tests."""
    files = [p for p in folder.rglob("*.qml") if "services" not in p.relative_to(folder).parts]
    return "\n".join(p.read_text() for p in sorted(files))


class TestShells(unittest.TestCase):
    def test_commands_bound_to_keys_exist_in_every_shell(self) -> None:
        for hypr in variants("hypr"):
            called = set(re.findall(r"qs ipc call bar (\w+)", (hypr / "hyprland.lua").read_text()))
            self.assertLessEqual({"power", "level", "launcher"}, called)
            for shell in variants("quickshell"):
                text = (shell / "shell.qml").read_text()
                with self.subTest(shell=shell.relative_to(REPO_ROOT)):
                    self.assertIn('target: "bar"', text)
                    self.assertEqual({c for c in called if not re.search(rf"function {c}\(", text)}, set())

    def test_every_shell_shows_notifications_and_asks_for_passwords(self) -> None:
        for shell in variants("quickshell"):
            with self.subTest(shell=shell.relative_to(REPO_ROOT)):
                self.assertRegex(qml(shell), r"(model|values): .*Notices\.live")
                self.assertIn("PolkitAgent {", qml(shell))

    def test_a_shell_with_a_list_of_past_notices_says_when_it_is_open(self) -> None:
        for shell in variants("quickshell"):
            with self.subTest(shell=shell.relative_to(REPO_ROOT)):
                lists = any("Notices.past" in p.read_text() for p in shell.rglob("*.qml") if p.name != "shell.qml")
                self.assertEqual('property: "listOpen"' in (shell / "shell.qml").read_text(), lists)

    def test_services_know_nothing_of_the_shell_around_them(self) -> None:
        for service in sorted((CONFIGS / "quickshell/services").glob("*.qml")):
            with self.subTest(service=service.name):
                self.assertNotRegex(service.read_text(), r"(?m)^import qs|\bTheme\.|\bPopups\.")

    def test_every_login_screen_uses_the_shared_login_and_starts_the_session(self) -> None:
        for greeter in variants("greeter"):
            with self.subTest(greeter=greeter.relative_to(REPO_ROOT)):
                self.assertEqual((greeter / "Login.qml").resolve(), CONFIGS / "greeter/Login.qml")
                screen = "\n".join(p.read_text() for p in greeter.glob("*.qml") if p.name != "Login.qml")
                self.assertIn("Login.submit(", screen)
                self.assertIn("Login.launch()", screen)


if __name__ == "__main__":
    unittest.main()
