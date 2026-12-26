"""The bar's notification service, run by a real Quickshell on a private bus, without a display."""

import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any, Callable

from tests.helpers import REPO_ROOT

try:
    from gi.repository import Gio, GLib
except ImportError:
    Gio = GLib = None

NAME = "org.freedesktop.Notifications"
QML = REPO_ROOT / "configs/quickshell"
CRITICAL = 2

# Logs the state whenever it changes: after a config reload, qs refuses ipc calls offscreen.
SHELL = """
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services

ShellRoot {
    readonly property bool paused: Notices.paused

    Timer {
        property string last
        interval: 20
        running: true
        repeat: true
        onTriggered: {
            const f = n => ({ summary: n.summary, body: n.body, count: n.count, picture: n.picture, closing: n.closing });
            const now = JSON.stringify({ paused: Notices.paused, screen: Notices.screen, live: Notices.live.map(f), held: Notices.held.map(f), past: Notices.past.map(f) });
            if (now !== last)
                console.log("STATE" + now);
            last = now;
        }
    }
    IpcHandler {
        target: "test"
        function pause(): void { Notices.togglePause(); }
        function popup(name: string): void { Popups.open = name; }
        function screen(name: string): void { Notices.screen = name; }
        function point(index: int, on: bool): void { Notices.live[index].pointedAt = on; }
        function remove(): void { Notices.remove(Notices.live[0]); }
        function again(): void { Notices.showAgain(Notices.past[0]); }
    }
}
"""


@unittest.skipUnless(Gio and shutil.which("qs") and shutil.which("dbus-daemon"), "needs quickshell, dbus-daemon and python-gobject")
class TestNotices(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(prefix="dots-test-", ignore_cleanup_errors=True)
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.config = self.tmp / "config"
        (self.config / "services").mkdir(parents=True)
        shutil.copy(QML / "Popups.qml", self.config)
        shutil.copy(QML / "services/Notices.qml", self.config / "services")
        (self.config / "shell.qml").write_text(SHELL)
        self.log = self.tmp / "log"
        dirs = {name: str(self.tmp / name) for name in ("XDG_RUNTIME_DIR", "XDG_DATA_HOME", "XDG_DATA_DIRS", "XDG_STATE_HOME", "XDG_CACHE_HOME")}
        for path in dirs.values():
            Path(path).mkdir(mode=0o700)
        display = ("WAYLAND_DISPLAY", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE")
        self.env = {k: v for k, v in os.environ.items() if k not in display} | dirs | {"QT_QPA_PLATFORM": "offscreen"}

        bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address"], env=self.env, stdout=subprocess.PIPE, text=True)
        self.addCleanup(self.stop, bus)
        assert bus.stdout
        address = bus.stdout.readline().strip()
        self.env["DBUS_SESSION_BUS_ADDRESS"] = address
        flags = Gio.DBusConnectionFlags
        self.bus = Gio.DBusConnection.new_for_address_sync(address, flags.AUTHENTICATION_CLIENT | flags.MESSAGE_BUS_CONNECTION, None, None)
        with self.log.open("w") as log:
            shell = subprocess.Popen(["qs", "-p", str(self.config)], env=self.env, stdout=log, stderr=log)
        self.addCleanup(self.stop, shell)
        self.wait(lambda s: s["live"] == [])

    def stop(self, process: subprocess.Popen[Any]) -> None:
        process.kill()
        process.wait()
        if process.stdout:
            process.stdout.close()

    def state(self) -> dict[str, Any] | None:
        lines = [line for line in self.log.read_text().splitlines() if "STATE{" in line]
        return json.loads(lines[-1].split("STATE", 1)[1]) if lines else None

    def wait(self, condition: Callable[[dict[str, Any]], bool]) -> dict[str, Any]:
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            state = self.state()
            if state and condition(state):
                return state
            time.sleep(0.02)
        self.fail(f"last state: {self.state()}")

    def call(self, *args: str) -> None:
        subprocess.run(["qs", "-p", str(self.config), "ipc", "call", "test", *args], env=self.env, check=True, capture_output=True)

    def send(self, summary: str, body: str = "", replaces: int = 0, timeout: int = -1, urgency: int = 1, image: str = "", wait: bool = True) -> int:
        hints = {"urgency": GLib.Variant("y", urgency)}
        if image:
            hints["image-path"] = GLib.Variant("s", image)
        args = GLib.Variant("(susssasa{sv}i)", ("test", replaces, "", summary, body, [], hints, timeout))
        call = (NAME, "/org/freedesktop/Notifications", NAME, "Notify", args, None, Gio.DBusCallFlags.NONE, 10000, None)
        if wait:
            return self.bus.call_sync(*call)[0]
        self.bus.call(*call)
        return 0

    def withdraw(self, notice: int) -> None:
        self.bus.call_sync(NAME, "/org/freedesktop/Notifications", NAME, "CloseNotification", GLib.Variant("(u)", (notice,)), None, Gio.DBusCallFlags.NONE, 10000, None)

    def names(self, notices: list[dict[str, Any]]) -> list[str]:
        return [n["summary"] for n in notices if not n["closing"]]

    def test_shows_then_lists(self) -> None:
        self.send("a", timeout=300)
        self.wait(lambda s: self.names(s["live"]) == ["a"])
        self.wait(lambda s: s["live"] == [] and self.names(s["past"]) == ["a"])

    def test_text(self) -> None:
        self.send("a", "<b>x</b> &#x27;&#39;&amp; &#99999999; &#0; &nope; &constructor;", image="/tmp/a b#1?.png")
        notice = self.wait(lambda s: s["live"])["live"][0]
        self.assertEqual(notice["body"], "x ''& &#99999999; &#0; &nope; &constructor;")
        self.assertEqual(notice["picture"], "file:///tmp/a%20b%231%3F.png")

    def test_long_text_does_not_block(self) -> None:
        start = time.monotonic()
        self.send("<a" * 80_000)
        self.send("b")
        self.wait(lambda s: "b" in self.names(s["live"]))
        self.assertLess(time.monotonic() - start, 3)

    def test_updates_at_once(self) -> None:
        ids = {name: self.send(name, "1") for name in "ab"}
        for name, notice in ids.items():
            self.send(name, "2", replaces=notice, wait=False)
        self.wait(lambda s: [n["body"] for n in s["live"]] == ["2", "2"])

    def test_update_while_leaving(self) -> None:
        notice = self.send("a", "1", timeout=300)
        self.wait(lambda s: s["live"] and s["live"][0]["closing"])
        self.send("a", "2", replaces=notice, timeout=60_000)
        time.sleep(0.5)
        self.assertEqual([(n["body"], n["closing"]) for n in self.state()["live"]], [("2", False)])

    def test_normal_after_many_critical(self) -> None:
        for i in range(8):
            self.send(f"critical {i}", urgency=CRITICAL)
        self.send("a")
        self.wait(lambda s: len(s["live"]) == 9)
        time.sleep(0.4)
        self.assertIn("a", self.names(self.state()["live"]))

    def test_burst_spares_the_one_pointed_at(self) -> None:
        self.send("first")
        self.wait(lambda s: s["live"])
        self.call("point", "0", "true")
        for i in range(12):
            self.send(f"{i}")
        state = self.wait(lambda s: self.names(s["live"])[-1:] == ["11"] and len(s["live"]) == 8)
        self.assertEqual(self.names(state["live"])[0], "first")

    def test_withdrawn_while_pointed_at(self) -> None:
        notice = self.send("a")
        self.wait(lambda s: s["live"])
        self.call("point", "0", "true")
        self.withdraw(notice)
        time.sleep(0.5)
        self.assertEqual(self.names(self.state()["live"]), ["a"])
        self.call("point", "0", "false")
        self.wait(lambda s: s["live"] == [])

    def test_sent_anew_after_withdrawal(self) -> None:
        notice = self.send("a", urgency=CRITICAL)
        self.wait(lambda s: s["live"])
        self.call("point", "0", "true")
        self.withdraw(notice)
        self.send("a", urgency=CRITICAL)
        self.wait(lambda s: s["live"][0]["count"] == 2)
        self.call("point", "0", "false")
        time.sleep(0.5)
        self.assertEqual(self.names(self.state()["live"]), ["a"])

    def test_burst_beside_progress(self) -> None:
        notice = self.send("copy", "0%", timeout=60_000)
        for i in range(20):
            self.send(f"{i}", timeout=60_000)
            self.send("copy", f"{i + 1}%", replaces=notice, timeout=60_000)
            time.sleep(0.03)
        self.wait(lambda s: len(s["live"]) == 8 and "19" in self.names(s["live"]))

    def test_update_in_the_open_list_while_paused(self) -> None:
        self.call("popup", "notices")
        notice = self.send("copy", "1%")
        self.send("other")
        self.wait(lambda s: len(s["past"]) == 2)
        self.call("pause")
        self.wait(lambda s: s["paused"])
        self.send("copy", "2%", replaces=notice)
        state = self.wait(lambda s: "2%" in [n["body"] for n in s["past"] + s["held"]])
        self.assertEqual(self.names(state["past"]), ["other", "copy"])

    def test_remove_critical(self) -> None:
        self.send("a", urgency=CRITICAL)
        self.wait(lambda s: s["live"])
        self.call("remove")
        self.wait(lambda s: s["live"] == [])
        time.sleep(0.5)
        self.assertEqual(self.state()["past"], [])

    def test_progress_with_the_list_open(self) -> None:
        self.call("popup", "notices")
        notice = 0
        for i in range(30):
            notice = self.send("copy", f"{i}%", replaces=notice)
        self.wait(lambda s: [n["body"] for n in s["past"]] == ["29%"])
        self.call("popup", "")
        self.send("copy", "30%", replaces=notice)
        self.wait(lambda s: [n["body"] for n in s["live"]] == ["30%"])

    def test_screen_gone(self) -> None:
        self.send("a", urgency=CRITICAL)
        there = self.wait(lambda s: s["live"])["screen"]
        self.call("screen", "unplugged")
        self.wait(lambda s: s["screen"] == "unplugged")
        self.send("b")
        self.wait(lambda s: len(s["live"]) == 2 and s["screen"] == there)

    def test_pause(self) -> None:
        self.call("pause")
        kept, withdrawn = self.send("kept"), self.send("withdrawn")
        self.wait(lambda s: self.names(s["held"]) == ["kept", "withdrawn"])
        self.withdraw(withdrawn)
        self.wait(lambda s: self.names(s["held"]) == ["kept"] and self.names(s["past"]) == ["withdrawn"])
        self.call("again")
        self.wait(lambda s: self.names(s["live"]) == ["withdrawn"] and s["paused"])
        self.call("pause")
        self.wait(lambda s: self.names(s["live"]) == ["withdrawn", "kept"] and s["held"] == [])

    def test_show_again_beside_a_twin(self) -> None:
        self.send("a", timeout=300)
        self.wait(lambda s: s["past"])
        self.send("a", timeout=60_000)
        self.wait(lambda s: s["live"])
        self.call("again")
        state = self.wait(lambda s: s["past"] == [])
        self.assertEqual([n["count"] for n in state["live"]], [2])

    def test_reload_while_paused(self) -> None:
        self.call("pause")
        for name in "abc":
            self.send(name)
        self.wait(lambda s: len(s["held"]) == 3)
        self.log.write_text("")
        with (self.config / "shell.qml").open("a") as shell:
            shell.write("// changed\n")
        self.wait(lambda s: s["paused"] and sorted(self.names(s["held"])) == ["a", "b", "c"] and s["past"] == [])


if __name__ == "__main__":
    unittest.main()
