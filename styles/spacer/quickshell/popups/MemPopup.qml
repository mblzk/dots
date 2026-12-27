import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

BarPopup {
    id: root

    readonly property real gib: 1073741824
    // apps + shared = used; cache is reclaimable, so it sits apart from "used".
    readonly property var parts: [["apps", Memory.used - Memory.shared, Theme.alpha(Theme.gray, 0.75)], ["shared", Memory.shared, Theme.alpha(Theme.gray, 0.4)], ["cache", Memory.cached, Theme.alpha(Theme.orange, 0.4)], ["free", Math.max(0, Memory.total - Memory.used - Memory.cached), Theme.alpha(Theme.gray, 0.07)]]
    property int hoveredPart: -1
    property string armed: ""

    function gb(v) {
        return (v / gib).toFixed(1);
    }

    Timer {
        id: disarm
        interval: 3000
        onTriggered: root.armed = ""
    }

    ColumnLayout {
        width: parent.width
        spacing: 4

        PanelHeader {
            title: "MEMORY"
            detail: root.gb(Memory.total) + " GiB · " + (Memory.swapTotal > 0 ? "swap " + root.gb(Memory.swapTotal) + " GiB" : "no swap")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 6

            Label {
                Layout.alignment: Qt.AlignBaseline
                text: root.gb(Memory.used)
                font.pixelSize: Theme.bigSize
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: "GiB used"
                color: Theme.g45
                font.pixelSize: 14
            }
            Item {
                Layout.fillWidth: true
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: "pressure"
                color: Theme.g45
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: Memory.pressure > 0 ? Memory.pressure.toFixed(2) + "%" : "none"
                color: Memory.pressure > 10 ? Theme.red : Memory.pressure > 0 ? Theme.orange : Theme.g90
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: 8

            Row {
                id: stack
                anchors.fill: parent
                spacing: 1

                Repeater {
                    id: segments
                    model: root.parts.length

                    delegate: Rectangle {
                        required property int index
                        readonly property var part: root.parts[index]
                        width: Math.max(0, (stack.width - 3) * part[1] / Math.max(1, Memory.total))
                        height: stack.height
                        color: part[2]
                        border.width: root.hoveredPart === index ? 1 : 0
                        border.color: Theme.g45

                        HoverHandler {
                            onHoveredChanged: root.hoveredPart = hovered ? parent.index : (root.hoveredPart === parent.index ? -1 : root.hoveredPart)
                        }
                    }
                }
            }

            Readout {
                visible: root.hoveredPart >= 0
                z: 10
                y: -height - 6
                x: Math.max(-10, Math.min(parent.width - width + 10, (segments.itemAt(root.hoveredPart)?.x ?? 0)))
                title: root.hoveredPart < 0 ? "" : root.parts[root.hoveredPart][0]
                rows: root.hoveredPart < 0 ? [] : [["size", (root.parts[root.hoveredPart][1] / root.gib).toFixed(2) + " GiB", root.parts[root.hoveredPart][2]], ["of total", Math.round(100 * root.parts[root.hoveredPart][1] / Math.max(1, Memory.total)) + "%"]]
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            columns: 2
            columnSpacing: 18
            rowSpacing: 3

            Repeater {
                // The count, not the list: a new list would rebuild every row on each sample.
                model: root.parts.length

                delegate: RowLayout {
                    required property int index
                    readonly property var part: root.parts[index]
                    Layout.fillWidth: true

                    Rectangle {
                        implicitWidth: 7
                        implicitHeight: 7
                        color: parent.part[2]
                        border.width: 1
                        border.color: Theme.g07
                    }
                    Label {
                        text: parent.part[0]
                        color: Theme.g45
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Label {
                        text: root.gb(parent.part[1])
                        color: Theme.g90
                    }
                }
            }
        }
        KeyValue {
            Layout.topMargin: 2
            key: "available"
            value: root.gb(Memory.available) + " GiB"
        }

        Section {
            title: "USED · 15 MIN"
        }
        Chart {
            Layout.fillWidth: true
            Layout.topMargin: 6
            implicitHeight: 40
            grid: true
            capacity: Sampler.longLength
            max: Memory.total
            axisFmt: v => root.gb(v) + "G"
            timeFmt: t => Qt.formatTime(new Date(t), "hh:mm")
            times: Memory.history.times
            series: [{
                    values: Memory.history.values,
                    color: Theme.alpha(Theme.gray, 0.7),
                    fill: Theme.alpha(Theme.gray, 0.06),
                    name: "used",
                    fmt: v => (v / root.gib).toFixed(2) + " GiB"
                }]
        }

        KeyValue {
            visible: Memory.swapTotal > 0
            Layout.topMargin: 10
            key: "swap"
            value: root.gb(Memory.swapUsed) + " / " + root.gb(Memory.swapTotal) + " GiB"
        }
        Rectangle {
            visible: Memory.swapTotal > 0
            Layout.fillWidth: true
            implicitHeight: 3
            color: Theme.g12

            Rectangle {
                width: parent.width * Memory.swapPercent / 100
                height: parent.height
                color: Theme.g70
            }
        }

        Section {
            title: "TOP APPS"
        }

        Repeater {
            model: Processes.apps

            delegate: ProcRow {
                required property var modelData
                name: modelData.name
                sub: modelData.count > 1 ? "×" + modelData.count : ""
                fraction: modelData.rss / Math.max(1, Processes.apps[0]?.rss ?? 1)
                value: modelData.rss >= root.gib ? (modelData.rss / root.gib).toFixed(2) + "G" : Math.round(modelData.rss / 1048576) + "M"
                armed: root.armed === modelData.name
                onArm: {
                    root.armed = modelData.name;
                    disarm.restart();
                }
                onKill: {
                    root.armed = "";
                    Processes.killApp(modelData.name);
                }
            }
        }
    }
}
