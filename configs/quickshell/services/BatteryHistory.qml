pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The last 4 hours from UPower's own log, binned to 5 minutes. Read only while the power
// panel is open, and refreshed once a minute there.
Singleton {
    id: root

    property bool active: false
    readonly property int span: 4 * 3600
    readonly property int bin: 300
    // One entry per bin, oldest first: { t (ms), percent, watts, onAC }; percent/watts may be NaN.
    property var bins: []
    // Mean discharge rate over the last 10 minutes, NaN if not discharging in that window.
    property real recentWatts: NaN

    function _parse(txt) {
        const now = Date.now() / 1000, n = span / bin, start = now - span;
        const out = Array.from({
            length: n + 1
        }, (_, i) => ({
                    t: (start + i * bin) * 1000,
                    pc: [],
                    w: [],
                    ac: false
                }));
        let recent = [];
        for (const line of txt.split("\n")) {
            const f = line.split("|");
            if (f.length < 4)
                continue;
            const t = Number(f[1]), v = Number(f[2]), i = Math.round((t - start) / bin);
            if (i < 0 || i > n || !isFinite(v))
                continue;
            // upowerd writes a "0.000 unknown" line each time it starts; it isn't a reading.
            if (f[3] === "unknown")
                continue;
            const discharging = f[3] === "discharging";
            if (f[0] === "c")
                out[i].pc.push(v);
            else if (f[0] === "r") {
                if (!discharging)
                    out[i].ac = true;
                else
                    out[i].w.push(v);
                if (discharging && t > now - 600)
                    recent.push(v);
            }
        }
        const mean = a => a.length ? a.reduce((x, y) => x + y, 0) / a.length : NaN;
        // UPower logs only on change, so carry the last known percentage across quiet bins.
        let lastPc = NaN;
        bins = out.map(b => {
            const pc = mean(b.pc);
            if (!isNaN(pc))
                lastPc = pc;
            return {
                t: b.t,
                percent: lastPc,
                watts: b.ac ? 0 : mean(b.w),
                onAC: b.ac
            };
        });
        recentWatts = mean(recent);
    }

    onActiveChanged: if (active)
        proc.running = true

    Process {
        id: proc
        command: ["sh", Quickshell.shellDir + "/services/scripts/battery-history.sh", String(root.span)]
        stdout: StdioCollector {
            onStreamFinished: root._parse(text)
        }
    }

    Timer {
        interval: 60000
        running: root.active
        repeat: true
        onTriggered: proc.running = true
    }
}
