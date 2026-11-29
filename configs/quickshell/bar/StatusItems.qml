import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

RowLayout {
    id: root

    readonly property alias cpuItem: cpuButton

    signal toggleCpu

    spacing: Theme.spacing

    BarItem {
        id: cpuButton
        minWidth: 95
        clickable: true
        onClicked: root.toggleCpu()

        Label {
            icon: true
            text: "\u{F035B}"
        }
        Label {
            text: Math.round(Cpu.usage) + "%"
        }
    }

    BarItem {
        tooltip: `${(Memory.used / 1073741824).toFixed(1)} / ${(Memory.total / 1073741824).toFixed(1)} GiB`

        Label {
            icon: true
            text: "\u{EFC5}"
        }
        Label {
            text: (Memory.used / 1073741824).toFixed(1) + " GiB"
        }
    }

    BarItem {
        minWidth: 200
        tooltip: !Net.connected ? "Disconnected" : Net.ssid !== "" ? `${Net.ssid} (${Math.round(Net.signal * 100)}%)\n${Net.iface}` : Net.iface

        Label {
            visible: !Net.connected
            color: Theme.red
            text: "offline"
        }
        Label {
            visible: Net.connected
            icon: true
            text: "\u{EAB7}"
        }
        Label {
            visible: Net.connected
            text: Net.format(Net.up)
        }
        Label {
            visible: Net.connected
            icon: true
            text: "\u{EAB4}"
        }
        Label {
            visible: Net.connected
            text: Net.format(Net.down)
        }
    }

    BarItem {
        id: battery
        visible: Battery.available
        minWidth: 95
        tooltip: {
            const left = Battery.formatDuration(Battery.secondsLeft);
            if (Battery.charging)
                return `Charging · ${Battery.watts.toFixed(1)} W` + (left ? ` · full in ${left}` : "");
            if (Battery.discharging)
                return `${Battery.watts.toFixed(1)} W` + (left ? ` · ${left} left` : "");
            return "Plugged in";
        }

        readonly property color fg: Battery.charging ? Theme.orange : Battery.low ? Theme.red : Theme.gray

        Label {
            icon: true
            color: battery.fg
            text: Battery.charging ? "\u{F0084}" : Battery.low ? "\u{F0083}" : Battery.percent < 30 ? "\u{F12A1}" : Battery.percent < 70 ? "\u{F12A2}" : "\u{F12A3}"
        }
        Label {
            color: battery.fg
            text: Battery.percent + "%"
        }
    }

    BarItem {
        clickable: true
        tooltip: Dunst.paused ? `Notifications paused (${Dunst.waiting} waiting)` : "Notifications on"
        onClicked: Dunst.toggle()

        Label {
            icon: true
            color: Dunst.paused ? Theme.orange : Theme.gray
            text: Dunst.paused ? "\u{F009B}" : "\u{F009A}"
        }
        Label {
            visible: Dunst.paused && Dunst.waiting > 0
            color: Theme.orange
            text: Dunst.waiting
        }
    }
}
