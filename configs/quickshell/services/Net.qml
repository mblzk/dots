pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.components

Singleton {
    id: root

    property string iface: ""
    readonly property bool connected: iface !== ""
    // Bytes per second.
    property real up: 0
    property real down: 0
    readonly property Series upHistory: Series {
        length: Sampler.shortLength
    }
    readonly property Series downHistory: Series {
        length: Sampler.shortLength
    }

    readonly property var wifi: {
        for (const dev of Networking.devices.values) {
            if (dev.type !== DeviceType.Wifi || !dev.connected)
                continue;
            for (const n of dev.networks.values)
                if (n.connected)
                    return n;
        }
        return null;
    }
    readonly property string ssid: wifi?.name ?? ""
    readonly property real signal: wifi?.signalStrength ?? 0

    property var _prev: null

    function format(bytesPerSec) {
        const k = bytesPerSec / 1024;
        return k < 1024 ? k.toFixed(1) + "K" : (k / 1024).toFixed(1) + "M";
    }

    function _parseRoute(txt) {
        let best = null;
        for (const l of txt.split("\n").slice(1)) {
            const f = l.trim().split(/\s+/);
            if (f.length < 8 || f[1] !== "00000000" || f[7] !== "00000000")
                continue;
            if (!best || Number(f[6]) < best.metric)
                best = {
                    name: f[0],
                    metric: Number(f[6])
                };
        }
        iface = best?.name ?? "";
    }

    function _parseDev(txt) {
        const now = Date.now();
        let cur = null;
        for (const l of txt.split("\n")) {
            const [name, rest] = l.split(":");
            if (rest === undefined || name.trim() !== iface)
                continue;
            const f = rest.trim().split(/\s+/).map(Number);
            cur = {
                iface: iface,
                rx: f[0],
                tx: f[8],
                t: now
            };
        }
        if (cur && _prev && _prev.iface === cur.iface && now > _prev.t && cur.rx >= _prev.rx && cur.tx >= _prev.tx) {
            const dt = (now - _prev.t) / 1000;
            down = (cur.rx - _prev.rx) / dt;
            up = (cur.tx - _prev.tx) / dt;
        } else {
            down = 0;
            up = 0;
        }
        _prev = cur;
        upHistory.push(up);
        downHistory.push(down);
    }

    FileView {
        id: route
        path: "/proc/net/route"
        onLoaded: root._parseRoute(text())
    }

    FileView {
        id: dev
        path: "/proc/net/dev"
        onLoaded: root._parseDev(text())
    }

    Connections {
        target: Sampler
        function onTick() {
            route.reload();
            dev.reload();
        }
    }
}
