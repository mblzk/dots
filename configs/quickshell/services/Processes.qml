pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Top processes by *current* CPU usage. top's first iteration reports averages since
// process start, so we take the second one. Only sampled while `active`.
Singleton {
    id: root

    property bool active: false
    property var list: []
    readonly property int count: 5

    function _parse(txt) {
        const iterations = txt.split(/^top - /m);
        const lines = iterations[iterations.length - 1].split("\n");
        const h = lines.findIndex(l => /^\s*PID\s/.test(l));
        if (h < 0)
            return;
        // Column positions come from the header so a custom toprc layout still parses.
        const cols = lines[h].trim().split(/\s+/);
        const pid = cols.indexOf("PID"), cpu = cols.indexOf("%CPU"), mem = cols.indexOf("%MEM"), cmd = cols.indexOf("COMMAND");
        if ([pid, cpu, mem, cmd].includes(-1) || cmd !== cols.length - 1)
            return;
        list = lines.slice(h + 1).filter(l => l.trim() !== "").slice(0, count).map(l => {
            const f = l.trim().split(/\s+/);
            return {
                pid: Number(f[pid]),
                cpu: Number(f[cpu]),
                mem: Number(f[mem]),
                name: f.slice(cmd).join(" ")
            };
        });
    }

    onActiveChanged: {
        if (!active)
            list = [];
        else if (!proc.running)
            proc.running = true;
    }

    Process {
        id: proc
        command: ["top", "-b", "-n", "2", "-d", "1", "-o", "%CPU", "-w", "512"]
        environment: ({
                LC_ALL: "C"
            })
        stdout: StdioCollector {
            onStreamFinished: if (root.active)
                root._parse(text)
        }
        onExited: if (root.active)
            again.start()
    }

    Timer {
        id: again
        interval: 1000
        onTriggered: if (root.active)
            proc.running = true
    }
}
