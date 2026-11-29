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
    // Soft blocks only: a hardware switch isn't something the kill switch can undo.
    readonly property bool allBlocked: radios.length > 0 && radios.every(r => r.soft)
    property int _failures: 0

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

    // Machines without radios have no /dev/rfkill; don't run (or respawn) for nothing.
    Process {
        id: events
        running: Caps.ready && Caps.radios.length > 0
        command: ["rfkill", "event"]
        stdout: SplitParser {
            onRead: line => {
                root._failures = 0;
                root._onLine(line);
            }
        }
        onExited: if (root._failures++ < 5)
            restart.start()
    }

    Timer {
        id: restart
        interval: 5000 * Math.pow(2, root._failures)
        onTriggered: events.running = Caps.radios.length > 0
    }
}
