import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.components
import qs.services

BarPopup {
    id: root

    readonly property string batName: Caps.batteries[0]?.name ?? ""
    readonly property var limitBattery: Caps.batteries.find(b => b.endThreshold) ?? null
    property int limit: 0
    // The 10-minute mean from UPower's log is steadier than the instantaneous rate.
    readonly property real avgWatts: isFinite(BatteryHistory.recentWatts) ? BatteryHistory.recentWatts : Battery.watts
    readonly property real etaMinutes: Battery.discharging && avgWatts > 0.1 ? Battery.dev.energy / avgWatts * 60 : 0
    property int cycles: -1
    // UPower's aggregate display device has no health data; the battery itself does.
    readonly property var battery: UPower.devices.values.find(d => d.isLaptopBattery) ?? null

    function clock(minutesAhead) {
        return Qt.formatTime(new Date(Date.now() + minutesAhead * 60000), "hh:mm");
    }

    function dur(m) {
        m = Math.round(m);
        return Math.floor(m / 60) + "h " + String(m % 60).padStart(2, "0") + "m";
    }

    FileView {
        path: root.visible && root.batName !== "" ? `/sys/class/power_supply/${root.batName}/cycle_count` : ""
        onLoaded: root.cycles = parseInt(text())
    }

    FileView {
        id: endThreshold
        path: root.visible && root.limitBattery ? `/sys/class/power_supply/${root.limitBattery.name}/charge_control_end_threshold` : ""
        onLoaded: root.limit = parseInt(text())
    }

    Connections {
        target: Privileged
        function onChargeLimitApplied() {
            endThreshold.reload();
        }
    }

    ColumnLayout {
        width: parent.width
        spacing: 4

        PanelHeader {
            title: "POWER"
            detail: [root.batName, root.battery?.healthSupported ? `health ${Math.round(root.battery.healthPercentage)}%` : "", root.cycles > 0 ? `${root.cycles} cycles` : ""].filter(s => s !== "").join(" · ")
        }

        RowLayout {
            Layout.fillWidth: true

            Label {
                Layout.alignment: Qt.AlignBaseline
                text: Battery.percent + "%"
                font.pixelSize: Theme.bigSize
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: Battery.charging ? "charging" : Battery.discharging ? "discharging" : "on AC"
                color: Battery.charging ? Theme.orange : Theme.g45
                font.pixelSize: 14
            }
            Item {
                Layout.fillWidth: true
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                visible: Battery.watts > 0.05
                text: Battery.watts.toFixed(1) + " W now"
                color: Theme.g90
            }
        }

        PowerChart {
            Layout.fillWidth: true
            Layout.topMargin: 26
            Layout.bottomMargin: 18
            bins: BatteryHistory.bins
            percent: Battery.percent
            projecting: Battery.discharging && root.etaMinutes > 0
            etaMinutes: root.etaMinutes
            avgWatts: root.avgWatts
            limit: root.limit
        }

        KeyValue {
            visible: Battery.discharging
            key: "empty at"
            value: root.etaMinutes > 0 ? "≈ " + root.clock(root.etaMinutes) + "  · in " + root.dur(root.etaMinutes) : "—"
        }
        KeyValue {
            visible: Battery.charging && Battery.percent < 99 && Battery.secondsLeft >= 60
            key: "full at"
            value: "≈ " + root.clock(Battery.secondsLeft / 60) + "  · in " + root.dur(Battery.secondsLeft / 60)
        }
        KeyValue {
            visible: Battery.discharging
            key: "avg draw · 10 min"
            value: root.avgWatts.toFixed(1) + " W"
        }

        Section {
            visible: Caps.canSetChargeLimit && root.limitBattery !== null
            title: "CHARGE LIMIT"

            Tabs {
                options: ["80", "90", "100"]
                labels: ({
                        "80": "80%",
                        "90": "90%",
                        "100": "100%"
                    })
                current: String(root.limit)
                onPicked: v => Privileged.setChargeLimit(root.limitBattery.name, Number(v), root.limitBattery.startThreshold)
            }
        }
        Label {
            visible: Privileged.chargeError !== ""
            Layout.fillWidth: true
            text: Privileged.chargeError
            color: Theme.red
            font.pixelSize: Theme.smallSize
            wrapMode: Text.Wrap
        }

        RowLayout {
            visible: Caps.canControlDevices
            Layout.fillWidth: true
            Layout.topMargin: 8

            Item {
                Layout.fillWidth: true
            }
            FlatButton {
                text: "DEVICES ↗"
                onClicked: {
                    Devices.open = true;
                    root.dismissed();
                }
            }
        }
    }
}
