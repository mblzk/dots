pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Event-driven: dunst emits PropertiesChanged for `paused` and `waitingLength`, so one idle
// monitor process replaces polling. A fresh query runs at start and whenever dunst restarts.
Singleton {
    id: root

    property bool paused: false
    property int waiting: 0

    property int _pendingToggles: 0

    function toggle() {
        if (toggleProc.running)
            _pendingToggles++;
        else
            toggleProc.running = true;
    }

    function _onSignal(line) {
        if (line.includes("is now owned by") || line.includes("is owned by")) {
            query.running = true;
            return;
        }
        if (line.includes("does not have an owner")) {
            paused = false;
            waiting = 0;
            return;
        }
        if (!line.includes("org.dunstproject.cmd0"))
            return;
        const p = line.match(/'paused': <(true|false)>/);
        if (p)
            paused = p[1] === "true";
        const w = line.match(/'waitingLength': <(?:uint32 )?(\d+)>/);
        if (w)
            waiting = Number(w[1]);
    }

    Process {
        id: query
        running: true
        command: ["sh", "-c", "dunstctl is-paused; dunstctl count waiting"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [p, w] = text.trim().split("\n");
                root.paused = p === "true";
                root.waiting = parseInt(w) || 0;
            }
        }
    }

    Process {
        id: monitor
        running: true
        command: ["gdbus", "monitor", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications"]
        stdout: SplitParser {
            onRead: line => root._onSignal(line)
        }
        onExited: restart.start()
    }

    Timer {
        id: restart
        interval: 5000
        onTriggered: monitor.running = true
    }

    Process {
        id: toggleProc
        command: ["dunstctl", "set-paused", "toggle"]
        onExited: {
            if (root._pendingToggles > 0) {
                root._pendingToggles--;
                running = true;
            }
        }
    }
}
