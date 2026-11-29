pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components

Singleton {
    id: root

    property real usage: 0
    property var coreUsage: []
    property var coreMhz: []
    readonly property real avgMhz: coreMhz.length ? coreMhz.reduce((a, b) => a + b, 0) / coreMhz.length : 0
    property real temp: -1
    property var load: []
    readonly property Series history: Series {
        length: Sampler.shortLength
    }
    readonly property Series longHistory: Series {
        length: Sampler.longLength
    }

    property var _prev: []

    function _parseStat(txt) {
        const cur = txt.split("\n").filter(l => l.startsWith("cpu")).map(l => {
            // Only the first 8 fields: guest/guest_nice are already counted in user/nice.
            const f = l.trim().split(/\s+/).slice(1, 9).map(Number);
            return {
                idle: f[3] + f[4],
                total: f.reduce((a, b) => a + b, 0)
            };
        });
        if (_prev.length === cur.length) {
            const pct = cur.map((c, i) => {
                const dt = c.total - _prev[i].total;
                return dt > 0 ? 100 * (dt - (c.idle - _prev[i].idle)) / dt : 0;
            });
            usage = pct[0];
            coreUsage = pct.slice(1);
            history.push(usage);
            longHistory.accumulate(usage);
        }
        _prev = cur;
    }

    function _parseFreq(txt) {
        coreMhz = txt.split("\n").filter(l => l.startsWith("cpu MHz")).map(l => parseFloat(l.split(":")[1]));
    }

    FileView {
        id: stat
        path: "/proc/stat"
        onLoaded: root._parseStat(text())
    }

    FileView {
        id: cpuinfo
        path: "/proc/cpuinfo"
        onLoaded: root._parseFreq(text())
    }

    FileView {
        id: loadavg
        path: "/proc/loadavg"
        onLoaded: root.load = text().split(" ").slice(0, 3).map(Number)
    }

    FileView {
        id: tempFile
        path: Caps.tempPath
        onLoaded: root.temp = parseInt(text()) / 1000
    }

    Connections {
        target: Sampler
        function onTick() {
            stat.reload();
            cpuinfo.reload();
            loadavg.reload();
            if (Caps.tempPath !== "")
                tempFile.reload();
        }
        function onLongTick() {
            root.longHistory.pushAverage();
        }
    }
}
