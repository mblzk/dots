import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.components
import qs.services

// Per-device power control, opened from the power panel. Everything shown is read-only
// sysfs; the first change asks for authentication (polkit) and starts the root helper,
// which stays until the window closes or LOCK is pressed.
FloatingWindow {
    id: root

    property bool showAll: false
    property string openAddr: ""
    readonly property var groups: [["radios", "RADIOS"], ["wired", "WIRED"], ["peripherals", "PERIPHERALS"], ["core", "CORE"], ["other", "OTHER"]]
    readonly property var shown: Devices.devices.filter(d => showAll || (d.group !== "other" && d.group !== "core"))

    function awake(d) {
        const total = d.active + d.suspended;
        return total > 0 ? Math.round(100 * d.active / total) : (d.runtime === "active" ? 100 : 0);
    }

    function status(d) {
        if (d.runtime === "gone")
            return ["gone", Theme.red];
        if (d.rfkill && d.rfkill.soft)
            return ["radio blocked", Theme.red];
        if (d.driver === "")
            return ["no driver", Theme.g45];
        const ps = d.state !== "" ? d.state + " · " : "";
        if (d.runtime === "suspended")
            return [ps + "suspended", Theme.g70];
        if (d.control === "on" && d.runtime === "active")
            return [ps + "never sleeps", Theme.orange];
        return [ps + (d.runtime === "unsupported" ? "no runtime pm" : d.runtime), d.runtime === "active" ? Theme.green : Theme.g70];
    }

    title: "Devices"
    implicitWidth: 900
    implicitHeight: Math.min(820, body.implicitHeight + 36)
    color: Theme.panelBg
    visible: Devices.open
    onVisibleChanged: if (!visible)
        Devices.open = false

    component Row_: Item {
        id: row

        required property var modelData
        // The row (modelData) is stable; live power state merges in without rebuilding it.
        readonly property var d: Object.assign({}, modelData, Devices.status[modelData.key] ?? {
                driver: "",
                runtime: "gone",
                control: "",
                state: "",
                active: 0,
                suspended: 0,
                wakeup: ""
            }, {
                rfkill: Devices.radios[modelData.key] ?? null
            })
        readonly property bool expanded: root.openAddr === d.addr
        readonly property var st: root.status(d)

        Layout.fillWidth: true
        implicitHeight: line.implicitHeight + (expanded ? controls.implicitHeight + 12 : 0) + 12

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -6
            anchors.rightMargin: -6
            color: row.expanded || hover.hovered ? Theme.g04 : "transparent"
        }
        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }

        RowLayout {
            id: line
            y: 6
            width: parent.width
            spacing: 10

            TapHandler {
                onTapped: root.openAddr = row.expanded ? "" : row.d.addr
            }
            Rectangle {
                implicitWidth: 7
                implicitHeight: 7
                radius: 3.5
                color: row.st[1] === Theme.g70 || row.st[1] === Theme.g45 ? Theme.g25 : row.st[1]
            }
            Label {
                Layout.preferredWidth: 120
                text: row.d.label
                color: Theme.g90
            }
            Label {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.minimumWidth: 0
                text: row.d.model + (row.d.driver ? " · " + row.d.driver : "") + " · " + row.d.addr
                color: Theme.g25
                elide: Text.ElideRight
            }
            Label {
                Layout.preferredWidth: 170
                Layout.minimumWidth: 170
                text: row.st[0]
                color: row.st[1]
                elide: Text.ElideRight
            }
            RowLayout {
                // Fixed: its fill-width label would otherwise claim the row's spare space.
                Layout.fillWidth: false
                Layout.preferredWidth: 96
                Layout.maximumWidth: 96
                spacing: 8

                Rectangle {
                    implicitWidth: 44
                    implicitHeight: 3
                    color: Theme.g12

                    Rectangle {
                        width: parent.width * root.awake(row.d) / 100
                        height: parent.height
                        color: Theme.g70
                    }
                }
                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: root.awake(row.d) + "%"
                    color: Theme.g70
                }
            }
            Label {
                text: "›"
                rotation: row.expanded ? 90 : 0
                color: row.expanded ? Theme.orange : Theme.g25
            }
        }

        GridLayout {
            id: controls
            visible: row.expanded
            x: 28
            y: line.y + line.implicitHeight + 10
            width: parent.width - 34
            columns: 4
            columnSpacing: 12
            rowSpacing: 8

            Label {
                text: "runtime pm"
                color: Theme.g45
                font.pixelSize: Theme.smallSize
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: pm.implicitHeight

                Tabs {
                    id: pm
                    visible: !row.d.protected && (row.d.control === "auto" || row.d.control === "on")
                    options: ["auto", "on"]
                    labels: ({
                            auto: "auto",
                            on: "always on"
                        })
                    current: row.d.control
                    onPicked: v => Devices.act(row.d, "pm", v)
                }
                Label {
                    visible: !pm.visible
                    text: row.d.protected ? "protected" : "—"
                    color: Theme.g25
                }
            }
            Label {
                text: "wake"
                color: Theme.g45
                font.pixelSize: Theme.smallSize
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: wake.implicitHeight

                Tabs {
                    id: wake
                    visible: row.d.wakeup === "enabled" || row.d.wakeup === "disabled"
                    options: ["enabled", "disabled"]
                    current: row.d.wakeup
                    onPicked: v => Devices.act(row.d, "wake", v)
                }
                Label {
                    visible: !wake.visible
                    text: "—"
                    color: Theme.g25
                }
            }

            Label {
                text: "radio"
                color: Theme.g45
                font.pixelSize: Theme.smallSize
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: radio.implicitHeight

                Tabs {
                    id: radio
                    visible: row.d.rfkill !== null
                    options: ["on", "blocked"]
                    current: row.d.rfkill?.soft ? "blocked" : "on"
                    onPicked: v => Devices.act(row.d, "rfkill", v === "blocked")
                }
                Label {
                    visible: !radio.visible
                    text: "—"
                    color: Theme.g25
                }
            }
            Label {
                text: "driver"
                color: Theme.g45
                font.pixelSize: Theme.smallSize
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: 24

                FlatButton {
                    visible: !row.d.protected && row.d.driver !== "" && row.d.driver !== "usb"
                    text: "UNBIND " + row.d.driver.toUpperCase()
                    onClicked: Devices.act(row.d, "unbind")
                }
                Label {
                    visible: row.d.protected || row.d.driver === "" || row.d.driver === "usb"
                    text: row.d.protected ? "protected" : row.d.driver === "" ? "none" : row.d.driver
                    color: Theme.g25
                }
            }

            Label {
                text: "device"
                color: Theme.g45
                font.pixelSize: Theme.smallSize
            }
            Item {
                Layout.fillWidth: true
                Layout.columnSpan: 3
                implicitHeight: 28

                HoldButton {
                    visible: !row.d.protected
                    text: row.d.bus === "pci" ? "REMOVE FROM BUS" : "DEAUTHORIZE"
                    duration: 1500
                    onTriggered: Devices.act(row.d, "remove")
                }
                Label {
                    visible: row.d.protected
                    anchors.verticalCenter: parent.verticalCenter
                    text: "protected · holds a mounted filesystem, drives a display, or bridges other devices"
                    color: Theme.g25
                    font.pixelSize: Theme.smallSize
                }
            }

            Label {
                Layout.columnSpan: 4
                text: row.d.path
                color: Theme.g25
                font.pixelSize: Theme.smallSize
                elide: Text.ElideMiddle
                Layout.fillWidth: true
            }
        }
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: 18
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: body
            width: parent.width
            spacing: 2

            PanelHeader {
                title: "DEVICES"
                detail: Devices.devices.filter(d => d.bus === "pci").length + " pci · " + Devices.devices.filter(d => d.bus === "usb").length + " usb"
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: 6
                spacing: 12

                Tabs {
                    options: ["relevant", "all"]
                    current: root.showAll ? "all" : "relevant"
                    onPicked: v => root.showAll = v === "all"
                }
                Item {
                    Layout.fillWidth: true
                }
                Label {
                    visible: Battery.available
                    text: "DRAW"
                    font.pixelSize: Theme.labelSize
                    font.letterSpacing: 1.8
                    color: Theme.g45
                }
                Chart {
                    visible: Battery.available
                    implicitWidth: 180
                    implicitHeight: 18
                    capacity: 60
                    lineWidth: 1
                    times: Devices.draw.times
                    series: [{
                            values: Devices.draw.values,
                            color: Theme.orange,
                            fill: Theme.alpha(Theme.orange, 0.12),
                            name: "draw",
                            fmt: v => v.toFixed(1) + " W"
                        }]
                }
                Label {
                    visible: Battery.available
                    text: Battery.watts.toFixed(1) + " W"
                    color: Theme.g90
                }
                FlatButton {
                    text: Privileged.unlocked ? "ROOT · LOCK" : "READ-ONLY"
                    tint: Privileged.unlocked ? Theme.orange : Theme.g45
                    onClicked: Privileged.unlocked ? Privileged.lock() : Privileged.unlock()
                }
            }

            Label {
                visible: Devices.error !== ""
                Layout.fillWidth: true
                text: Devices.error
                color: Theme.red
                font.pixelSize: Theme.smallSize
            }

            Repeater {
                model: root.groups

                delegate: ColumnLayout {
                    id: group

                    required property var modelData
                    readonly property var members: root.shown.filter(d => d.group === modelData[0])

                    Layout.fillWidth: true
                    visible: members.length > 0
                    spacing: 0

                    Label {
                        Layout.topMargin: 12
                        Layout.bottomMargin: 2
                        text: group.modelData[1]
                        font.pixelSize: Theme.labelSize
                        font.letterSpacing: 2
                        color: Theme.g45
                    }
                    Repeater {
                        model: group.members

                        delegate: Row_ {}
                    }
                }
            }

            Label {
                visible: Devices.removed.length > 0
                Layout.topMargin: 12
                text: "REMOVED"
                font.pixelSize: Theme.labelSize
                font.letterSpacing: 2
                color: Theme.red
            }
            Repeater {
                model: Devices.removed

                delegate: Label {
                    required property var modelData
                    text: modelData.label + " · " + modelData.model + " · " + modelData.addr
                    color: Theme.g45
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 14
                spacing: 8

                Label {
                    Layout.fillWidth: true
                    text: "changes reset on reboot"
                    color: Theme.g25
                    font.pixelSize: Theme.smallSize
                }
                FlatButton {
                    visible: Devices.removed.length > 0
                    text: "RESCAN BUS"
                    onClicked: Devices.rescan()
                }
                FlatButton {
                    text: "CLOSE"
                    onClicked: Devices.open = false
                }
            }
        }
    }
}
