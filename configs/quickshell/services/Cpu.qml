pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property real usage: 0
    property var coreUsage: []
    property var coreMhz: []
    readonly property real avgMhz: coreMhz.length ? coreMhz.reduce((a, b) => a + b, 0) / coreMhz.length : 0
    property real temp: -1
    property var history: []
    readonly property int historyLength: 90

    property var _prev: []
    property string _tempPath: ""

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
            history = history.concat([usage]).slice(-historyLength);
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
        id: tempFile
        path: root._tempPath
        onLoaded: root.temp = parseInt(text()) / 1000
    }

    // hwmon indices are not stable across boots; resolve the CPU sensor by driver name.
    Process {
        running: true
        command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do case $(cat $h/name) in coretemp|k10temp|zenpower) echo $h/temp1_input; exit;; esac; done"]
        stdout: StdioCollector {
            onStreamFinished: root._tempPath = text.trim()
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            stat.reload();
            cpuinfo.reload();
            if (root._tempPath !== "")
                tempFile.reload();
        }
    }
}
