pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The bar's only route to root: the two helpers in /usr/local/libexec, run through pkexec.
// Each validates its own arguments; nothing here is trusted by them.
Singleton {
    id: root

    readonly property string chargeHelper: "/usr/local/libexec/qs-charge-limit"
    readonly property string devctlHelper: "/usr/local/libexec/qs-devctl"

    property string chargeError: ""
    // The device session: one authenticated helper process, kept while the window is open.
    readonly property bool unlocked: devctl.running && _ready
    property string lastReply: ""
    property bool _ready: false
    property var _queue: []

    signal chargeLimitApplied
    signal replied(string line)

    // end 100 means "no limit": start 0, so the firmware charges whenever below full.
    function setChargeLimit(battery, end, hasStart) {
        const start = !hasStart ? "-" : end >= 100 ? "0" : String(end - 5);
        chargeError = "";
        charge.command = ["pkexec", chargeHelper, "set", battery, start, String(end)];
        charge.running = true;
    }

    function unlock() {
        if (!devctl.running)
            devctl.running = true;
    }

    function send(line) {
        if (unlocked)
            devctl.write(line + "\n");
        else {
            _queue = _queue.concat([line]);
            unlock();
        }
    }

    function lock() {
        _queue = [];
        if (devctl.running)
            devctl.write("quit\n");
    }

    Process {
        id: charge
        stderr: StdioCollector {
            onStreamFinished: root.chargeError = text.trim()
        }
        onExited: code => {
            if (code === 0)
                root.chargeLimitApplied();
            else if (root.chargeError === "")
                root.chargeError = code === 126 ? "not authorised" : "failed (" + code + ")";
        }
    }

    Process {
        id: devctl
        command: ["pkexec", root.devctlHelper]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (line === "ready") {
                    root._ready = true;
                    for (const q of root._queue)
                        devctl.write(q + "\n");
                    root._queue = [];
                    return;
                }
                root.lastReply = line;
                root.replied(line);
            }
        }
        // Cancelled authentication (pkexec exits 126/127) or quit: drop anything queued.
        onExited: {
            root._ready = false;
            root._queue = [];
        }
    }
}
