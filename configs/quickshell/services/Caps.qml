pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// What this machine has. Everything hardware-dependent in the shell reads from here, so
// a missing battery or radio hides its UI instead of breaking it.
Singleton {
    id: root

    property bool ready: false
    property string cpuModel: ""
    property int threads: 0
    // [{ name, endThreshold, startThreshold }]
    property var batteries: []
    // [{ name, kind }], kind: wifi | ethernet | wwan | wireguard | tun
    property var interfaces: []
    // [{ index, type, name }]
    property var radios: []
    property string tempPath: ""
    property string pkgManager: ""
    property string pkgLog: ""
    property string zone: ""
    property string terminal: ""
    property string monitor: ""
    // Root helpers found installed: "qs-charge-limit", "qs-devctl".
    property var helpers: []
    property real lat: NaN
    property real lon: NaN

    readonly property bool hasBattery: batteries.length > 0
    readonly property bool hasChargeLimit: batteries.some(b => b.endThreshold)
    readonly property bool canSetChargeLimit: hasChargeLimit && helpers.includes("qs-charge-limit")
    readonly property bool canControlDevices: helpers.includes("qs-devctl")
    readonly property bool hasLocation: !isNaN(lat) && !isNaN(lon)

    // Runs a command in the user's terminal, e.g. inTerminal(["journalctl", "-b"]).
    function inTerminal(argv) {
        if (terminal !== "")
            Quickshell.execDetached((terminal === "wezterm" ? ["wezterm", "start", "--"] : [terminal, "-e"]).concat(argv));
    }

    function refresh() {
        probe.running = true;
    }

    // ISO 6709 as used by zone1970.tab: ±DDMM[SS]±DDDMM[SS].
    function _iso6709(s) {
        const m = s.match(/^([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$/);
        if (!m)
            return null;
        const dms = (sign, d, mi, se) => (sign === "-" ? -1 : 1) * (Number(d) + Number(mi) / 60 + Number(se ?? 0) / 3600);
        return [dms(m[1], m[2], m[3], m[4]), dms(m[5], m[6], m[7], m[8])];
    }

    function _parse(txt) {
        let terminal = "", monitor = "", model = "", threads = 0, tempPath = "", pkgManager = "", pkgLog = "", zone = "", lat = NaN, lon = NaN, override = null;
        const batteries = [], interfaces = [], radios = [], helpers = [];
        for (const line of txt.split("\n")) {
            const f = line.split("|");
            switch (f[0]) {
            case "cpu":
                model = f[1].replace(/\(R\)|\(TM\)|CPU @.*$/g, "").replace(/^Intel\s+Core\s+/, "").replace(/\s+/g, " ").trim();
                threads = Number(f[2]);
                break;
            case "bat":
                batteries.push({ name: f[1], endThreshold: f[2] === "1", startThreshold: f[3] === "1" });
                break;
            case "if":
                interfaces.push({ name: f[1], kind: f[2] });
                break;
            case "rf":
                radios.push({ index: Number(f[1]), type: f[2], name: f[3] });
                break;
            case "temp":
                tempPath = f[1];
                break;
            case "pkg":
                pkgManager = f[1];
                pkgLog = f[2];
                break;
            case "zone": {
                const c = _iso6709(f[2]);
                zone = f[1];
                if (c)
                    [lat, lon] = c;
                break;
            }
            case "helper":
                helpers.push(f[1]);
                break;
            case "term":
                terminal = f[1];
                break;
            case "monitor":
                monitor = f[1];
                break;
            case "loc":
                override = [parseFloat(f[1]), parseFloat(f[2])];
                break;
            }
        }
        if (override && !isNaN(override[0]) && !isNaN(override[1]))
            [lat, lon] = override;
        cpuModel = model;
        root.threads = threads;
        root.batteries = batteries;
        root.interfaces = interfaces;
        root.radios = radios;
        root.tempPath = tempPath;
        root.pkgManager = pkgManager;
        root.pkgLog = pkgLog;
        root.zone = zone;
        root.terminal = terminal;
        root.monitor = monitor;
        root.helpers = helpers;
        root.lat = lat;
        root.lon = lon;
        ready = true;
    }

    Process {
        id: probe
        running: true
        command: ["sh", Quickshell.shellDir + "/scripts/caps.sh"]
        stdout: StdioCollector {
            onStreamFinished: root._parse(text)
        }
    }
}
