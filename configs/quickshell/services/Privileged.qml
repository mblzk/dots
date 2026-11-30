pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The bar's only route to root: the two helpers in /usr/local/libexec, run through pkexec.
// Each validates its own arguments; nothing here is trusted by them.
Singleton {
    id: root

    readonly property string pkexec: "/usr/bin/pkexec"
    readonly property string chargeHelper: "/usr/local/libexec/qs-charge-limit"
    readonly property string devctlHelper: "/usr/local/libexec/qs-devctl"

    property string chargeError: ""
    // The device session: one authenticated helper process, kept while the window is open.
    readonly property bool unlocked: devctl.running && _ready
    property string lastReply: ""
    property bool _ready: false
    // "quit" has been written; commands sent now wait for a fresh session.
    property bool _quitting: false
    property var _queue: []

    signal chargeLimitApplied
    signal replied(string line)
    signal failed(string reason)

    // end 100 means "no limit": start 0, so the firmware charges whenever below full.
    function setChargeLimit(battery, end, hasStart) {
        const start = !hasStart ? "-" : end >= 100 ? "0" : String(end - 5);
        chargeError = "";
        charge.command = [pkexec, chargeHelper, "set", battery, start, String(end)];
        charge.running = true;
    }

    function unlock() {
        if (!devctl.running)
            devctl.running = true;
    }

    function send(line) {
        if (unlocked && !_quitting)
            devctl.write(line + "\n");
        else {
            _queue = _queue.concat([line]);
            if (!_quitting)
                unlock();
        }
    }

    function lock() {
        _queue = [];
        if (devctl.running && !_quitting) {
            _quitting = true;
            devctl.write("quit\n");
        }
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
                root.chargeError = code === 126 ? "authentication cancelled" : "failed (" + code + ")";
        }
    }

    Process {
        id: devctl
        command: [root.pkexec, root.devctlHelper]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (line === "ready") {
                    root._ready = true;
                    if (!root._quitting) {
                        for (const q of root._queue)
                            devctl.write(q + "\n");
                        root._queue = [];
                    }
                    return;
                }
                root.lastReply = line;
                root.replied(line);
            }
        }
        onExited: code => {
            const wasQuitting = root._quitting;
            root._ready = false;
            root._quitting = false;
            // pkexec: 126 = authentication cancelled or refused, 127 = not authorized.
            if (code === 126 || code === 127) {
                if (root._queue.length)
                    root.failed(code === 126 ? "authentication cancelled" : "not authorized");
                root._queue = [];
            } else if (wasQuitting && root._queue.length) {
                // Something was requested while the old session was closing: start a new one.
                devctl.running = true;
            } else
                root._queue = [];
        }
    }
}
