pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Process lists for the panels, sampled only while a panel that shows them is open.
// `list`: top processes by *current* CPU. top's first iteration reports averages since
// process start, so the second one is used.
// `apps`: resident memory summed per executable, because one browser is many processes.
Singleton {
    id: root

    property bool active: false
    property bool appsActive: false
    property var list: []
    property var apps: []
    readonly property int count: 5

    function kill(pid) {
        Quickshell.execDetached(["kill", String(pid)]);
        again.restart();
    }

    function killApp(name) {
        // pkill takes a regular expression; escape the name so it matches literally.
        Quickshell.execDetached(["pkill", "-x", "-u", Quickshell.env("USER"), name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")]);
        appsAgain.restart();
    }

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

    function _parseApps(txt) {
        const byName = {};
        for (const l of txt.split("\n")) {
            const m = l.match(/^\s*(\d+)\s+(.+)$/);
            if (!m)
                continue;
            const g = byName[m[2]] ?? (byName[m[2]] = {
                    name: m[2],
                    rss: 0,
                    count: 0
                });
            g.rss += Number(m[1]) * 1024;
            g.count++;
        }
        apps = Object.values(byName).sort((a, b) => b.rss - a.rss).slice(0, count);
    }

    onActiveChanged: {
        if (!active)
            list = [];
        else if (!proc.running)
            proc.running = true;
    }

    onAppsActiveChanged: {
        if (!appsActive)
            apps = [];
        else if (!appsProc.running)
            appsProc.running = true;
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
        interval: 2000
        onTriggered: if (root.active && !proc.running)
            proc.running = true
    }

    Process {
        id: appsProc
        // Own processes only: those are the ones the kill button can act on.
        command: ["ps", "-u", Quickshell.env("USER"), "-o", "rss=,comm="]
        stdout: StdioCollector {
            onStreamFinished: if (root.appsActive)
                root._parseApps(text)
        }
        onExited: if (root.appsActive)
            appsAgain.start()
    }

    Timer {
        id: appsAgain
        interval: 3000
        onTriggered: if (root.appsActive && !appsProc.running)
            appsProc.running = true
    }
}
