pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components

// Device inventory for the device manager. Read-only sysfs while the window is open: a full
// scan on open, then just power state every 2 s. Changes go through Privileged (root) except
// radio blocks, which the user may set directly through /dev/rfkill.
Singleton {
    id: root

    property bool open: false
    // [{ bus, addr, group, label, model, driver, runtime, control, state, active, suspended,
    //    wakeup, protected, path, rfkill: { index, soft } | null }]
    property var devices: []
    // Devices removed or deauthorized this session: [{ addr, label, model }]
    property var removed: []
    property string error: ""
    readonly property Series draw: Series {
        length: 60
    }
    property var _rf: []

    function toggle() {
        open = !open;
    }

    function act(dev, cmd, arg) {
        error = "";
        if (cmd === "rfkill") {
            Quickshell.execDetached(["rfkill", arg ? "block" : "unblock", String(dev.rfkill.index)]);
            stateTimer.restart();
            return;
        }
        Privileged.send(cmd + " " + dev.addr + (arg ? " " + arg : ""));
    }

    function rescan() {
        error = "";
        Privileged.send("rescan");
    }

    // Each radio belongs to the deepest device above it (the Bluetooth module, not the USB
    // controller it hangs off).
    function _withRfkill(list) {
        const owner = {};
        for (const r of _rf) {
            let best = null;
            for (const d of list)
                if ((r.path === d.path || r.path.startsWith(d.path + "/")) && (!best || d.path.length > best.path.length))
                    best = d;
            if (best)
                owner[best.bus + best.addr] = r;
        }
        return list.map(d => {
            const r = owner[d.bus + d.addr];
            return Object.assign({}, d, {
                rfkill: r ? {
                    index: r.index,
                    soft: r.soft
                } : null
            });
        });
    }

    function _parseFull(text) {
        const out = [], rf = [];
        for (const l of text.split("\n")) {
            const f = l.split("|");
            if (f[0] === "d" && f.length >= 15)
                out.push({
                    bus: f[1],
                    addr: f[2],
                    group: f[3],
                    label: f[4],
                    model: f[5],
                    driver: f[6],
                    runtime: f[7],
                    control: f[8],
                    state: f[9],
                    active: Number(f[10]) || 0,
                    suspended: Number(f[11]) || 0,
                    wakeup: f[12],
                    protected: f[13] === "1",
                    path: f[14]
                });
            else if (f[0] === "rf")
                rf.push({
                    index: Number(f[1]),
                    soft: f[2] === "1",
                    path: f[3]
                });
        }
        _rf = rf;
        devices = _withRfkill(out);
    }

    function _parseState(text) {
        const byKey = {}, rf = [];
        for (const l of text.split("\n")) {
            const f = l.split("|");
            if (f[0] === "s" && f.length >= 10)
                byKey[f[1] + f[2]] = f;
            else if (f[0] === "rf")
                rf.push({
                    index: Number(f[1]),
                    soft: f[2] === "1",
                    path: f[3]
                });
        }
        _rf = rf;
        devices = _withRfkill(devices.filter(d => byKey[d.bus + d.addr]).map(d => {
            const f = byKey[d.bus + d.addr];
            return Object.assign({}, d, {
                driver: f[3],
                runtime: f[4],
                control: f[5],
                state: f[6],
                active: Number(f[7]) || 0,
                suspended: Number(f[8]) || 0,
                wakeup: f[9]
            });
        }));
    }

    onOpenChanged: {
        if (open) {
            error = "";
            full.running = true;
        } else {
            // Closing the window ends the root session.
            Privileged.lock();
        }
    }

    Connections {
        target: Privileged
        function onReplied(line) {
            const m = line.match(/^ok (\S+)(?: (\S+))?/);
            if (!m) {
                root.error = line.replace(/^err /, "");
                return;
            }
            if (m[1] === "remove") {
                const d = root.devices.find(x => x.addr === m[2]);
                if (d)
                    root.removed = root.removed.concat([{
                            addr: d.addr,
                            label: d.label,
                            model: d.model
                        }]);
            }
            if (m[1] === "rescan") {
                root.removed = [];
                full.running = true;
            } else
                stateTimer.restart();
        }
    }

    Connections {
        target: Sampler
        enabled: root.open
        function onTick() {
            root.draw.push(Battery.watts);
        }
    }

    Process {
        id: full
        command: ["sh", Quickshell.shellDir + "/scripts/devices.sh"]
        stdout: StdioCollector {
            onStreamFinished: root._parseFull(text)
        }
    }

    Process {
        id: stateProc
        command: ["sh", Quickshell.shellDir + "/scripts/devices.sh", "state"]
        stdout: StdioCollector {
            onStreamFinished: if (root.open && !full.running)
                root._parseState(text)
        }
    }

    Timer {
        id: stateTimer
        interval: 2000
        running: root.open
        repeat: true
        onTriggered: if (!stateProc.running)
            stateProc.running = true
    }
}
