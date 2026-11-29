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

    // Totals since boot for the current interface, in bytes.
    property real rxTotal: 0
    property real txTotal: 0
    property string gateway: ""

    // Kill switch. "soft": NetworkManager networking off (Bluetooth keeps working);
    // "hard": every radio rfkill-blocked as well.
    property bool networkingEnabled: true
    readonly property string mode: Rfkill.allBlocked ? "hard" : !networkingEnabled ? "soft" : "on"

    // Address and gateway latency are only gathered while the network panel is open.
    property bool detailed: false
    property string address: ""
    property real latency: NaN

    property var _prev: null

    function goOffline() {
        Quickshell.execDetached(["nmcli", "networking", "off"]);
        requery.restart();
    }

    function radioSilence() {
        Rfkill.blockAll();
        goOffline();
    }

    function restore() {
        if (Rfkill.allBlocked)
            Rfkill.unblockAll();
        Quickshell.execDetached(["nmcli", "networking", "on"]);
        requery.restart();
    }

    function _hexIp(h) {
        // /proc/net/route stores IPv4 addresses as little-endian hex.
        return [6, 4, 2, 0].map(i => parseInt(h.substr(i, 2), 16)).join(".");
    }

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
                    metric: Number(f[6]),
                    gw: f[2]
                };
        }
        iface = best?.name ?? "";
        gateway = best && best.gw !== "00000000" ? _hexIp(best.gw) : "";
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
            rxTotal = f[0];
            txTotal = f[8];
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

    onIfaceChanged: {
        requery.restart();
        if (detailed)
            Qt.callLater(() => addr.running = true);
    }
    onDetailedChanged: if (detailed) {
        addr.running = true;
        nmQuery.running = true;
        ping.running = gateway !== "";
    }

    Process {
        id: nmQuery
        running: true
        command: ["nmcli", "networking"]
        stdout: StdioCollector {
            onStreamFinished: root.networkingEnabled = text.trim() !== "disabled"
        }
    }

    Timer {
        id: requery
        interval: 800
        onTriggered: nmQuery.running = true
    }

    Process {
        id: addr
        command: ["ip", "-4", "-o", "addr", "show", "dev", root.iface]
        stdout: StdioCollector {
            onStreamFinished: root.address = (text.match(/inet (\S+)\//) ?? [, ""])[1]
        }
    }

    Process {
        id: ping
        command: ["ping", "-n", "-c", "1", "-W", "1", root.gateway]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/time=([\d.]+) ms/);
                root.latency = m ? parseFloat(m[1]) : NaN;
            }
        }
    }

    Timer {
        interval: 3000
        running: root.detailed && root.gateway !== ""
        repeat: true
        onTriggered: ping.running = true
    }

    Connections {
        target: Sampler
        function onTick() {
            route.reload();
            dev.reload();
        }
    }
}
