import QtQuick
import QtQuick.Layouts
import Quickshell.Networking
import qs
import qs.components
import qs.services

BarPopup {
    id: root

    readonly property var devices: {
        const byName = {};
        for (const d of Networking.devices.values)
            byName[d.name] = d;
        return byName;
    }
    readonly property var current: devices[Net.iface] ?? null
    readonly property bool wired: current?.type === DeviceType.Wired

    function rate(b) {
        return b < 1024 ? b.toFixed(0) + " B/s" : b < 1048576 ? (b / 1024).toFixed(1) + " KiB/s" : (b / 1048576).toFixed(2) + " MiB/s";
    }

    function bytes(b) {
        return b < 1073741824 ? (b / 1048576).toFixed(0) + " MiB" : (b / 1073741824).toFixed(2) + " GiB";
    }

    // Round scale tops in KiB/s or MiB/s rather than raw bytes.
    function niceRate(b) {
        const nice = v => {
            const e = Math.pow(10, Math.floor(Math.log10(v))), f = v / e;
            return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * e;
        };
        return b >= 1048576 ? nice(b / 1048576) * 1048576 : nice(Math.max(1, b / 1024)) * 1024;
    }

    function ifaceState(i) {
        const d = devices[i.name];
        if (i.name === Net.iface)
            return ["default", "on"];
        if (!d)
            return [i.kind === "wwan" || i.kind === "wireguard" || i.kind === "tun" ? "down" : "unmanaged", ""];
        if (d.connected)
            return ["connected", "on"];
        if (d.type === DeviceType.Wired && !d.hasLink)
            return ["no cable", ""];
        return ["down", ""];
    }

    component StateRow: RowLayout {
        id: sr

        property string kind
        property string dev
        property string state
        property string tone

        Layout.fillWidth: true

        Label {
            Layout.preferredWidth: 92
            text: sr.kind
            color: Theme.g70
        }
        Label {
            Layout.fillWidth: true
            text: sr.dev
            color: Theme.g25
            elide: Text.ElideRight
        }
        Rectangle {
            implicitWidth: 6
            implicitHeight: 6
            radius: 3
            color: sr.tone === "on" ? Theme.green : sr.tone === "blk" ? Theme.red : Theme.g25
        }
        Label {
            text: sr.state
            color: sr.tone === "blk" ? Theme.red : Theme.g70
        }
    }

    ColumnLayout {
        width: parent.width
        spacing: 4

        PanelHeader {
            title: "NETWORK"
            detail: Net.iface !== "" ? Net.iface + " · default route" : "no default route"
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 6

            Label {
                text: Net.mode === "hard" ? "radio silence" : Net.mode === "soft" ? "offline" : Net.ssid !== "" ? Net.ssid : Net.iface !== "" ? Net.iface : "disconnected"
                color: Net.mode === "hard" ? Theme.red : Net.mode === "soft" ? Theme.orange : Theme.gray
                font.pixelSize: 20
            }
            Item {
                Layout.fillWidth: true
            }
            Row {
                visible: Net.mode === "on" && Net.ssid !== ""
                spacing: 2

                Repeater {
                    model: [3, 5, 7, 10]

                    delegate: Rectangle {
                        required property int modelData
                        required property int index
                        anchors.bottom: parent.bottom
                        width: 3
                        height: modelData
                        color: index < Math.ceil(Net.signal * 4) ? Theme.g90 : Theme.g12
                    }
                }
            }
            Label {
                visible: Net.mode === "on" && (Net.ssid !== "" || root.wired)
                text: Net.ssid !== "" ? Math.round(Net.signal * 100) + "%" : (root.current?.linkSpeed ? root.current.linkSpeed + " Mb/s" : "")
                color: Theme.g90
            }
        }

        KeyValue {
            key: "↑ up"
            value: root.rate(Net.up)
        }
        KeyValue {
            key: "↓ down"
            value: root.rate(Net.down)
        }

        Chart {
            Layout.fillWidth: true
            Layout.topMargin: 22
            Layout.bottomMargin: 18
            implicitHeight: 44
            mode: "mirror"
            capacity: Sampler.shortLength
            nice: root.niceRate
            axisFmt: v => v >= 1048576 ? (v / 1048576) + " MiB/s" : (v / 1024) + " KiB/s"
            times: Net.upHistory.times
            series: [{
                    values: Net.upHistory.values,
                    color: Theme.alpha(Theme.gray, 0.6),
                    fill: Theme.alpha(Theme.gray, 0.4),
                    name: "↑ up",
                    fmt: root.rate
                }, {
                    values: Net.downHistory.values,
                    color: Theme.orange,
                    fill: Theme.alpha(Theme.orange, 0.6),
                    name: "↓ down",
                    fmt: root.rate
                }]
        }

        KeyValue {
            key: "local ip"
            value: Net.connected && Net.address !== "" ? Net.address : "—"
        }
        KeyValue {
            key: "gateway latency"
            value: isNaN(Net.latency) || !Net.connected ? "—" : Net.latency.toFixed(1) + " ms"
        }
        KeyValue {
            key: "since boot"
            value: "↑ " + root.bytes(Net.txTotal) + "   ↓ " + root.bytes(Net.rxTotal)
        }

        Section {
            visible: Caps.interfaces.length > 1
            title: "INTERFACES"
        }
        Repeater {
            model: Caps.interfaces.length > 1 ? Caps.interfaces : []

            delegate: StateRow {
                required property var modelData
                readonly property var st: root.ifaceState(modelData)
                kind: modelData.kind === "wifi" ? "wi-fi" : modelData.kind
                dev: modelData.name
                state: st[0]
                tone: st[1]
            }
        }

        Section {
            visible: Rfkill.radios.length > 0
            title: "RADIOS"
        }
        Repeater {
            model: Rfkill.radios

            delegate: StateRow {
                required property var modelData
                kind: modelData.type === "wlan" ? "wi-fi" : modelData.type
                dev: modelData.name
                state: modelData.hard ? "hard blocked" : modelData.soft ? "blocked" : "on"
                tone: modelData.hard || modelData.soft ? "blk" : "on"
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 14
            spacing: 8

            HoldButton {
                visible: Net.mode === "on"
                Layout.fillWidth: true
                text: "GO OFFLINE"
                tint: Theme.orange
                duration: 700
                onTriggered: Net.goOffline()
            }
            HoldButton {
                visible: Net.mode === "on" && Rfkill.radios.length > 0
                Layout.fillWidth: true
                text: "RADIO SILENCE"
                tint: Theme.red
                duration: 1500
                onTriggered: Net.radioSilence()
            }
            FlatButton {
                visible: Net.mode !== "on"
                Layout.fillWidth: true
                implicitHeight: 30
                text: Net.mode === "hard" ? "RESTORE RADIOS" : "RESTORE NETWORK"
                onClicked: Net.restore()
            }
        }
    }
}
