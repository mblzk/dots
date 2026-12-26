import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

RowLayout {
    id: root

    required property string screenName
    readonly property alias cpuItem: cpu
    readonly property alias memItem: mem
    readonly property alias netItem: net
    readonly property alias pwrItem: pwr
    readonly property alias noticesItem: notices

    signal toggle(string name)

    component Sep: Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 1
        implicitHeight: 12
        color: Theme.g12
    }

    component Value: Label {
        horizontalAlignment: Text.AlignRight
        color: Theme.g90
    }

    spacing: 0

    BarItem {
        id: cpu
        label: "CPU"
        clickable: true
        open: Popups.isOpen("cpu", root.screenName)
        onClicked: root.toggle("cpu")

        Chart {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 14
            capacity: 40
            floor: 25
            lineWidth: 1
            popupReadout: true
            cursorShape: Qt.PointingHandCursor
            times: Cpu.history.times.slice(-40)
            series: [{
                    values: Cpu.history.values.slice(-40),
                    color: Theme.orange,
                    fill: Theme.alpha(Theme.orange, 0.14),
                    name: "cpu",
                    fmt: v => v.toFixed(0) + "%"
                }]
        }
        Value {
            Layout.minimumWidth: 34
            text: Math.round(Cpu.usage) + "%"
        }
    }

    Sep {}

    BarItem {
        id: mem
        label: "MEM"
        clickable: true
        open: Popups.isOpen("mem", root.screenName)
        onClicked: root.toggle("mem")

        Rectangle {
            implicitWidth: 34
            implicitHeight: 3
            color: Theme.g12

            Rectangle {
                width: parent.width * Math.min(100, Memory.usedPercent) / 100
                height: parent.height
                color: Theme.g70
            }
        }
        Value {
            text: (Memory.used / 1073741824).toFixed(1)
        }
    }

    Sep {}

    BarItem {
        id: net
        label: "NET"
        clickable: true
        open: Popups.isOpen("net", root.screenName)
        onClicked: root.toggle("net")

        Label {
            visible: !Net.connected
            text: "OFFLINE"
            color: Theme.red
            font.pixelSize: Theme.smallSize
            font.letterSpacing: 1.4
        }
        Label {
            visible: Net.connected
            icon: true
            color: Theme.g45
            text: "\u{EAB7}"
        }
        Value {
            visible: Net.connected
            Layout.minimumWidth: 34
            text: Net.format(Net.up)
        }
        Label {
            visible: Net.connected
            icon: true
            color: Theme.g45
            text: "\u{EAB4}"
        }
        Value {
            visible: Net.connected
            Layout.minimumWidth: 34
            text: Net.format(Net.down)
        }
    }

    Sep {}

    BarItem {
        id: pwr
        visible: Battery.available
        label: "PWR"
        clickable: true
        open: Popups.isOpen("pwr", root.screenName)
        onClicked: root.toggle("pwr")

        readonly property color fill: Battery.charging ? Theme.orange : Battery.low ? Theme.red : Theme.g70

        Row {
            spacing: 1

            Repeater {
                model: 10

                delegate: Rectangle {
                    required property int index
                    width: 3
                    height: 9
                    color: index < Math.round(Battery.percent / 10) ? pwr.fill : Theme.g12
                }
            }
        }
        Value {
            color: Battery.charging ? Theme.orange : Battery.low ? Theme.red : Theme.g90
            text: Battery.percent + "%"
        }
    }

    Sep {
        visible: Battery.available
    }

    BarItem {
        id: notices
        clickable: true
        open: Popups.isOpen("notices", root.screenName)
        // Right click pauses without opening the list.
        onClicked: button => button === Qt.RightButton ? Notices.togglePause() : root.toggle("notices")

        Label {
            icon: true
            color: Notices.paused ? Theme.orange : Theme.g45
            text: Notices.paused ? "\u{F009B}" : "\u{F009A}"
        }
        Label {
            visible: Notices.paused && Notices.waiting > 0
            color: Theme.orange
            font.pixelSize: Theme.smallSize
            text: Notices.waiting
        }
    }
}
