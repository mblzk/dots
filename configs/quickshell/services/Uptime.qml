pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Boot time, read once; the clock's minute tick keeps the formatted uptime current.
Singleton {
    id: root

    property real boot: 0
    readonly property string text: boot > 0 ? format(clock.date.getTime() - boot) : ""

    function format(ms) {
        const s = Math.max(0, Math.floor(ms / 1000)), pad = n => String(n).padStart(2, "0");
        return `${Math.floor(s / 86400)}d ${pad(Math.floor(s % 86400 / 3600))}:${pad(Math.floor(s % 3600 / 60))}`;
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    FileView {
        path: "/proc/uptime"
        onLoaded: root.boot = Date.now() - parseFloat(text().split(" ")[0]) * 1000
    }
}
