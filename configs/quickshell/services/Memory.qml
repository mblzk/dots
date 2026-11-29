pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components

Singleton {
    id: root

    // All values in bytes.
    property real total: 0
    property real used: 0
    property real cached: 0
    property real shared: 0
    property real swapTotal: 0
    property real swapUsed: 0
    // PSI "some" over 10 s: the share of time at least one task stalled waiting for memory.
    property real pressure: 0
    readonly property real available: total - used
    readonly property real usedPercent: total > 0 ? 100 * used / total : 0
    readonly property real swapPercent: swapTotal > 0 ? 100 * swapUsed / swapTotal : 0
    readonly property Series history: Series {
        length: Sampler.longLength
    }

    function _parse(txt) {
        const kb = {};
        for (const l of txt.split("\n")) {
            const m = l.match(/^(\w+):\s+(\d+)/);
            if (m)
                kb[m[1]] = Number(m[2]) * 1024;
        }
        total = kb.MemTotal;
        used = kb.MemTotal - kb.MemAvailable;
        cached = (kb.Cached ?? 0) + (kb.SReclaimable ?? 0) - (kb.Shmem ?? 0);
        shared = kb.Shmem ?? 0;
        swapTotal = kb.SwapTotal;
        swapUsed = kb.SwapTotal - kb.SwapFree;
        history.accumulate(used);
    }

    FileView {
        id: psi
        path: "/proc/pressure/memory"
        onLoaded: root.pressure = parseFloat((text().match(/^some avg10=([\d.]+)/) ?? [, "0"])[1])
    }

    FileView {
        id: meminfo
        path: "/proc/meminfo"
        onLoaded: root._parse(text())
    }

    Connections {
        target: Sampler
        function onTick() {
            meminfo.reload();
            psi.reload();
        }
        function onLongTick() {
            root.history.pushAverage();
        }
    }
}
