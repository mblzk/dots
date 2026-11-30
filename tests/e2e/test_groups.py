import json
import unittest

from dots.observe import invoking_user
from tests.helpers import Sandbox

USER = invoking_user()


class TestGroups(unittest.TestCase):
    """[[group]]: supplementary group membership for the invoking user."""

    def setUp(self) -> None:
        self.sb = Sandbox(self)
        self.group_file = self.sb.root / "etc/group"

    def members(self, group: str) -> list[str]:
        for line in self.group_file.read_text().splitlines():
            name, _, _, members = line.split(":")
            if name == group:
                return [m for m in members.split(",") if m]
        raise KeyError(group)

    def item(self) -> dict | None:
        st = json.loads((self.sb.state / "state.json").read_text())
        return st["packs"].get("qsfull", {}).get("items", {}).get("group:systemd-journal")

    def apply(self, *argv: str) -> str:
        res = self.sb.run("apply", "--yes", *argv)
        self.assertEqual(res.code, 0, res.out + res.err)
        return res.out

    def test_group_add_in_root_batch(self) -> None:
        plan = self.sb.run("plan", "qsfull", "--show-root-script").out
        self.assertIn(f"+ group systemd-journal for {USER}  (takes effect after re-login)", plan)
        script = plan.split("root script:\n", 1)[1]
        lines = script.splitlines()
        gpasswd = next(i for i, ln in enumerate(lines) if ln.endswith(f"gpasswd -a {USER} systemd-journal"))
        pacman = next(i for i, ln in enumerate(lines) if "/pacman -S" in ln)
        first_file = next(i for i, ln in enumerate(lines) if ln.startswith("dots_put "))
        self.assertLess(pacman, gpasswd)
        self.assertLess(gpasswd, first_file)
        out = self.apply("qsfull")
        self.assertIn("group membership changes take effect after you log out and back in", out)
        self.assertEqual(self.members("systemd-journal"), [USER])
        self.assertEqual(self.item(), {"kind": "group", "name": "systemd-journal", "user": USER, "origin": "created"})
        self.assertIn(f"= group systemd-journal for {USER}", self.sb.run("plan", "qsfull").out)
        doc = self.sb.run("doctor", "-v").out
        self.assertIn(f"ok    group systemd-journal for {USER}", doc)
        self.assertIn("warn  group systemd-journal active in this session: re-login needed", doc)

    def test_existing_membership_is_adopted_and_left_on_uninstall(self) -> None:
        self.group_file.write_text(f"root:x:0:\nsystemd-journal:x:190:other,{USER}\n")
        self.assertIn("(adopt)", self.sb.run("plan", "qsfull").out)
        self.apply("qsfull")
        self.assertEqual(self.sb.calls_of("gpasswd"), [])
        self.assertEqual(self.item()["origin"], "adopted")
        res = self.sb.run("uninstall", "qsfull", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertIn("was a member before dots; left alone", res.out)
        self.assertEqual(self.sb.calls_of("gpasswd"), [])
        self.assertEqual(self.members("systemd-journal"), ["other", USER])

    def test_uninstall_removes_membership_dots_created(self) -> None:
        self.apply("qsfull")
        res = self.sb.run("uninstall", "qsfull", "--yes")
        self.assertEqual(res.code, 0, res.out + res.err)
        self.assertIn(["gpasswd", "-d", USER, "systemd-journal"], self.sb.calls())
        self.assertEqual(self.members("systemd-journal"), [])

    def test_missing_group_is_refused(self) -> None:
        self.group_file.write_text("root:x:0:\n")
        res = self.sb.run("plan", "qsfull")
        self.assertEqual(res.code, 1)
        self.assertIn("group missing: 'systemd-journal' does not exist in /etc/group", res.out)
        self.assertEqual(self.sb.run("apply", "qsfull", "--yes").code, 1)
        self.assertEqual(self.sb.calls(), [])

    def test_privileged_group_is_called_out(self) -> None:
        p = self.sb.repo / "packs/qsfull/pack.toml"
        p.write_text(p.read_text().replace('name = "systemd-journal"', 'name = "wheel"'))
        res = self.sb.run("plan", "qsfull")
        self.assertIn("warning: qsfull: adds you to the privileged group 'wheel'", res.out)
        self.assertNotIn("privileged group", Sandbox(self).run("plan", "qsfull").out)

    def test_doctor_reports_lost_membership(self) -> None:
        self.apply("qsfull")
        self.group_file.write_text("root:x:0:\nsystemd-journal:x:190:\n")
        res = self.sb.run("doctor")
        self.assertEqual(res.code, 1)
        self.assertIn(f"FAIL  group systemd-journal for {USER}: not a member of the group", res.out)


if __name__ == "__main__":
    unittest.main()
