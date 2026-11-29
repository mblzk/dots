pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Radio block state, event-driven: `rfkill event` replays every device on start, then
// prints a line per change and otherwise sleeps.
Singleton {
    id: root

    // index -> { soft, hard }
    property var state: ({})
    readonly property var radios: Caps.radios.map(r => Object.assign({}, r, {
            soft: state[r.index]?.soft ?? false,
            hard: state[r.index]?.hard ?? false
        }))
    readonly property bool allBlocked: radios.length > 0 && radios.every(r => r.soft || r.hard)

    function blockAll() {
        Quickshell.execDetached(["rfkill", "block", "all"]);
    }

    function unblockAll() {
        Quickshell.execDetached(["rfkill", "unblock", "all"]);
    }

    function _onLine(line) {
        const m = line.match(/idx (\d+) type \d+ op (\d+) soft (\d) hard (\d)/);
        if (!m)
            return;
        const next = Object.assign({}, state), idx = Number(m[1]), op = Number(m[2]);
        // op 0 = added, 1 = removed (e.g. a Bluetooth module powered off by firmware).
        if (op === 1)
            delete next[idx];
        else
            next[idx] = {
                soft: m[3] === "1",
                hard: m[4] === "1"
            };
        state = next;
        if (op !== 2 && Caps.ready && (op === 1 || !Caps.radios.some(r => r.index === idx)))
            Caps.refresh();
    }

    Process {
        id: events
        running: true
        command: ["rfkill", "event"]
        stdout: SplitParser {
            onRead: line => root._onLine(line)
        }
        onExited: restart.start()
    }

    Timer {
        id: restart
        interval: 5000
        onTriggered: events.running = true
    }
}
