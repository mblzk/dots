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
    // Stable between full scans, so the window's rows aren't rebuilt by state refreshes:
    // [{ key, bus, addr, group, label, model, protected, path }]
    property var devices: []
    // key -> { driver, runtime, control, state, active, suspended, wakeup }; absent = gone
    property var status: ({})
    // key -> { index, soft } for the radio each device owns
    property var radios: ({})
    // Removed or deauthorized this session: [{ addr, label, model }]
    property var removed: []
    property string error: ""
    readonly property Series draw: Series {
        length: 60
    }

    // Same token formats qs-devctl accepts; anything else in the scan is dropped.
    readonly property var _pci: /^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$/
    readonly property var _usb: /^[0-9]{1,3}-[0-9]{1,3}(\.[0-9]{1,3}){0,6}$/

    function toggle() {
        open = !open;
    }

    function act(dev, cmd, arg) {
        error = "";
        if (cmd === "rfkill") {
            const r = radios[dev.key];
            if (r)
                Quickshell.execDetached(["rfkill", arg ? "block" : "unblock", String(r.index)]);
            _soon();
            return;
        }
        Privileged.send(cmd + " " + dev.addr + (arg ? " " + arg : ""));
    }

    function rescan() {
        error = "";
        Privileged.send("rescan");
    }

    function _soon() {
        if (open)
            stateTimer.restart();
    }

    function _valid(bus, addr) {
        return bus === "pci" ? _pci.test(addr) : bus === "usb" ? _usb.test(addr) : false;
    }

    function _statusOf(f, i) {
        return {
            driver: f[i],
            runtime: f[i + 1],
            control: f[i + 2],
            state: f[i + 3],
            active: Number(f[i + 4]) || 0,
            suspended: Number(f[i + 5]) || 0,
            wakeup: f[i + 6]
        };
    }

    // Each radio belongs to the deepest device above it (the Bluetooth module, not the USB
    // controller it hangs off).
    function _assignRadios(rf) {
        const out = {};
        for (const r of rf) {
            let best = null;
            for (const d of devices)
                if ((r.path === d.path || r.path.startsWith(d.path + "/")) && (!best || d.path.length > best.path.length))
                    best = d;
            if (best)
                out[best.key] = {
                    index: r.index,
                    soft: r.soft
                };
        }
        radios = out;
    }

    function _rf(f) {
        return {
            index: Number(f[1]),
            soft: f[2] === "1",
            path: f[3]
        };
    }

    function _parseFull(text) {
        const list = [], st = {}, rf = [], seen = {};
        for (const l of text.split("\n")) {
            const f = l.split("|");
            if (f[0] === "d" && f.length === 15 && _valid(f[1], f[2]) && !seen[f[1] + f[2]]) {
                const key = f[1] + f[2];
                seen[key] = true;
                list.push({
                    key: key,
                    bus: f[1],
                    addr: f[2],
                    group: f[3],
                    label: f[4],
                    model: f[5],
                    protected: f[13] === "1",
                    path: f[14]
                });
                st[key] = _statusOf(f, 6);
            } else if (f[0] === "rf" && f.length === 4)
                rf.push(_rf(f));
        }
        devices = list;
        status = st;
        _assignRadios(rf);
    }

    function _parseState(text) {
        const st = {}, rf = [];
        for (const l of text.split("\n")) {
            const f = l.split("|");
            if (f[0] === "s" && f.length === 10 && _valid(f[1], f[2]))
                st[f[1] + f[2]] = _statusOf(f, 3);
            else if (f[0] === "rf" && f.length === 4)
                rf.push(_rf(f));
        }
        status = st;
        _assignRadios(rf);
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
                if (root.open)
                    full.running = true;
            } else
                root._soon();
        }
        function onFailed(reason) {
            root.error = reason;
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
        onTriggered: if (root.open && !stateProc.running)
            stateProc.running = true
    }
}
