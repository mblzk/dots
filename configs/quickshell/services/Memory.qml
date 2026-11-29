pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // All values in bytes.
    property real total: 0
    property real used: 0
    property real swapTotal: 0
    property real swapUsed: 0
    readonly property real usedPercent: total > 0 ? 100 * used / total : 0
    readonly property real swapPercent: swapTotal > 0 ? 100 * swapUsed / swapTotal : 0

    function _parse(txt) {
        const kb = {};
        for (const l of txt.split("\n")) {
            const m = l.match(/^(\w+):\s+(\d+)/);
            if (m)
                kb[m[1]] = Number(m[2]) * 1024;
        }
        total = kb.MemTotal;
        used = kb.MemTotal - kb.MemAvailable;
        swapTotal = kb.SwapTotal;
        swapUsed = kb.SwapTotal - kb.SwapFree;
    }

    FileView {
        id: meminfo
        path: "/proc/meminfo"
        onLoaded: root._parse(text())
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        onTriggered: meminfo.reload()
    }
}
