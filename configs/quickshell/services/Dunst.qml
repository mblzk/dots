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
    // Closed notifications, newest first: { id, app, summary, body, critical, time (ms) }.
    // Read only while something shows them.
    property var history: []
    property bool historyActive: false

    property int _pendingToggles: 0

    function toggle() {
        if (toggleProc.running)
            _pendingToggles++;
        else
            toggleProc.running = true;
    }

    function clear() {
        Quickshell.execDetached(["dunstctl", "history-clear"]);
    }

    function remove(id) {
        Quickshell.execDetached(["dunstctl", "history-rm", String(id)]);
    }

    function showAgain(id) {
        Quickshell.execDetached(["dunstctl", "history-pop", String(id)]);
    }

    // Bodies may carry the notification spec's markup.
    function _plain(s) {
        const names = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'" };
        return s.replace(/<br\s*\/?>/gi, "\n").replace(/<\/?(b|i|u|a|img)\b[^>]*>/gi, "").replace(/&(?:#(\d+)|(\w+));/g, (m, code, name) => code ? String.fromCodePoint(Number(code)) : names[name] ?? m).trim();
    }

    function _readHistory(json) {
        try {
            history = JSON.parse(json).data[0].map(n => ({
                        id: n.id.data,
                        app: n.appname.data,
                        summary: _plain(n.summary.data),
                        body: _plain(n.body.data),
                        critical: n.urgency.data === "CRITICAL",
                        // Microseconds since boot.
                        time: Uptime.boot + n.timestamp.data / 1000
                    }));
        } catch (err) {
            history = [];
        }
    }

    onHistoryActiveChanged: if (historyActive)
        historyQuery.running = true

    function _onSignal(line) {
        if (historyActive)
            settle.restart();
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

    // One notification closing sends several signals; read once they settle.
    Timer {
        id: settle
        interval: 100
        onTriggered: historyQuery.running = true
    }

    Process {
        id: historyQuery
        command: ["dunstctl", "history"]
        stdout: StdioCollector {
            onStreamFinished: root._readHistory(text)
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
