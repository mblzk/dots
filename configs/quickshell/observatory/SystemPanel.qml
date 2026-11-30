import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

// One compact row per resource: current value, a trace, two supporting numbers.
// The full detail lives in the bar's dropdowns.
SoftPanel {
    id: root

    readonly property real avgWatts: isFinite(BatteryHistory.recentWatts) ? BatteryHistory.recentWatts : Battery.watts
    readonly property real etaMinutes: Battery.discharging && avgWatts > 0.1 ? Battery.dev.energy / avgWatts * 60 : 0

    function short(b) {
        return b < 1048576 ? (b / 1024).toFixed(0) + "K" : (b / 1048576).toFixed(1) + "M";
    }

    component Stat: Label {
        Layout.alignment: Qt.AlignRight
        font.pixelSize: Theme.smallSize
        color: Theme.g45
    }

    component Resource: RowLayout {
        id: res

        property string label
        property string value
        default property alias chart: slot.data
        property alias stats: statCol.data

        Layout.fillWidth: true
        Layout.topMargin: 11
        Layout.bottomMargin: 11
        spacing: 16

        ColumnLayout {
            Layout.preferredWidth: 100
            spacing: 4

            Label {
                text: res.label
                font.pixelSize: Theme.labelSize
                font.letterSpacing: 1.8
                color: Theme.g45
            }
            Label {
                text: res.value
                font.pixelSize: 20
            }
        }
        Item {
            id: slot
            Layout.fillWidth: true
            Layout.minimumWidth: 120
            Layout.maximumWidth: 210
            Layout.preferredHeight: 34
        }
        Item {
            Layout.fillWidth: true
        }
        ColumnLayout {
            id: statCol
            spacing: 4
        }
    }

    component Divider: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.g07
    }

    ColumnLayout {
        width: parent.width
        spacing: 0

        PanelHeader {
            title: "SYSTEM"
            detail: "up " + Uptime.text
        }

        Resource {
            label: "CPU · 15M"
            value: Math.round(Cpu.usage) + "%"
            stats: [
                Stat {
                    text: Cpu.temp >= 0 ? Math.round(Cpu.temp) + "°C" : ""
                    color: Theme.g90
                },
                Stat {
                    text: (Cpu.avgMhz / 1000).toFixed(2) + " GHz"
                }
            ]

            Chart {
                anchors.fill: parent
                capacity: Sampler.longLength
                floor: 25
                lineWidth: 1
                timeFmt: t => Qt.formatTime(new Date(t), "hh:mm")
                times: Cpu.longHistory.times
                series: [{
                        values: Cpu.longHistory.values,
                        color: Theme.orange,
                        fill: Theme.alpha(Theme.orange, 0.12),
                        name: "cpu · avg",
                        fmt: v => v.toFixed(1) + "%"
                    }]
            }
        }
        Divider {}
        Resource {
            label: "MEM · 15M"
            value: (Memory.used / 1073741824).toFixed(1) + "G"
            stats: [
                Stat {
                    text: "pressure " + (Memory.pressure > 0 ? Memory.pressure.toFixed(1) + "%" : "0%")
                },
                Stat {
                    text: "avail " + (Memory.available / 1073741824).toFixed(1) + "G"
                }
            ]

            Chart {
                anchors.fill: parent
                capacity: Sampler.longLength
                max: Memory.total
                lineWidth: 1
                timeFmt: t => Qt.formatTime(new Date(t), "hh:mm")
                times: Memory.history.times
                series: [{
                        values: Memory.history.values,
                        color: Theme.alpha(Theme.gray, 0.7),
                        fill: Theme.alpha(Theme.gray, 0.05),
                        name: "used",
                        fmt: v => (v / 1073741824).toFixed(2) + " GiB"
                    }]
            }
        }
        Divider {}
        Resource {
            label: "NET · " + Math.round(Sampler.shortLength * Sampler.interval / 60000) + "M"
            value: Net.mode === "on" ? "↓ " + root.short(Net.down) : Net.mode === "soft" ? "offline" : "rf off"
            stats: [
                Stat {
                    text: Net.ssid !== "" ? Net.ssid + " · " + Math.round(Net.signal * 100) + "%" : Net.iface
                    color: Theme.g90
                },
                Stat {
                    text: "↑ " + root.short(Net.up)
                }
            ]

            Chart {
                anchors.fill: parent
                mode: "mirror"
                capacity: Sampler.shortLength
                times: Net.upHistory.times
                series: [{
                        values: Net.upHistory.values,
                        color: Theme.alpha(Theme.gray, 0.6),
                        fill: Theme.alpha(Theme.gray, 0.35),
                        name: "↑ up",
                        fmt: v => root.short(v) + "/s"
                    }, {
                        values: Net.downHistory.values,
                        color: Theme.orange,
                        fill: Theme.alpha(Theme.orange, 0.55),
                        name: "↓ down",
                        fmt: v => root.short(v) + "/s"
                    }]
            }
        }
        Divider {
            visible: Battery.available
        }
        Resource {
            visible: Battery.available
            Layout.bottomMargin: 2
            label: "PWR · 4H"
            value: Battery.percent + "%"
            stats: [
                Stat {
                    text: root.etaMinutes > 0 ? "empty " + Qt.formatTime(new Date(Date.now() + root.etaMinutes * 60000), "hh:mm") : Battery.charging ? "charging" : "on AC"
                    color: Theme.g90
                },
                Stat {
                    text: root.avgWatts.toFixed(1) + " W avg"
                }
            ]

            PowerChart {
                anchors.fill: parent
                labels: false
                drawHeight: 0
                topHeight: 34
                bins: BatteryHistory.bins
                percent: Battery.percent
                projecting: Battery.discharging && root.etaMinutes > 0
                etaMinutes: root.etaMinutes
                avgWatts: root.avgWatts
            }
        }
    }
}
