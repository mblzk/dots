import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

BarPopup {
    id: root

    property string range: "short"
    readonly property var series: range === "short" ? Cpu.history : Cpu.longHistory
    readonly property string shortLabel: Math.round(Sampler.shortLength * Sampler.interval / 60000) + "m"
    property int hoveredThread: -1
    property string armed: ""

    Timer {
        id: disarm
        interval: 3000
        onTriggered: root.armed = ""
    }

    ColumnLayout {
        width: parent.width
        spacing: 4

        PanelHeader {
            title: "CPU"
            detail: Caps.cpuModel + (Caps.threads ? ` · ${Caps.threads} threads` : "")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 6

            Label {
                text: Math.round(Cpu.usage) + "%"
                font.pixelSize: Theme.bigSize
            }
            Item {
                Layout.fillWidth: true
            }
            Label {
                color: Theme.g45
                text: (Cpu.avgMhz / 1000).toFixed(2) + " GHz" + (Cpu.temp >= 0 ? ` · ${Math.round(Cpu.temp)}°C` : "")
            }
        }

        Section {
            title: "USAGE"

            Tabs {
                options: ["short", "long"]
                labels: ({
                        short: root.shortLabel,
                        long: "15m"
                    })
                current: root.range
                onPicked: v => root.range = v
            }
        }

        Chart {
            Layout.fillWidth: true
            Layout.topMargin: 6
            implicitHeight: 54
            grid: true
            capacity: root.range === "short" ? Sampler.shortLength : Sampler.longLength
            floor: 25
            axisFmt: v => v + "%"
            timeFmt: t => Qt.formatTime(new Date(t), root.range === "short" ? "hh:mm:ss" : "hh:mm")
            times: root.series.times
            series: [{
                    values: root.series.values,
                    color: Theme.orange,
                    fill: Theme.alpha(Theme.orange, 0.16),
                    name: root.range === "short" ? "cpu" : "cpu · avg",
                    fmt: v => v.toFixed(1) + "%"
                }]
        }
        RowLayout {
            Layout.fillWidth: true

            Label {
                text: "−" + (root.range === "short" ? root.shortLabel : "15m")
                color: Theme.alpha(Theme.gray, 0.3)
                font.pixelSize: Theme.labelSize
            }
            Item {
                Layout.fillWidth: true
            }
            Label {
                text: "now"
                color: Theme.alpha(Theme.gray, 0.3)
                font.pixelSize: Theme.labelSize
            }
        }

        Section {
            title: "THREADS"

            Label {
                visible: Cpu.load.length === 3
                text: "load " + Cpu.load.map(v => v.toFixed(2)).join(" · ")
                color: Theme.g25
                font.pixelSize: Theme.headerSize
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.topMargin: 4
            implicitHeight: 34

            Row {
                id: threads
                width: parent.width
                spacing: 4

                Repeater {
                    model: Cpu.coreUsage.length

                    delegate: Column {
                        id: thread

                        required property int index

                        width: (threads.width - (Cpu.coreUsage.length - 1) * threads.spacing) / Cpu.coreUsage.length
                        spacing: 3

                        Rectangle {
                            width: parent.width
                            height: 20
                            color: Theme.g07

                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: parent.height * Math.min(100, Cpu.coreUsage[thread.index] ?? 0) / 100
                                color: Theme.orange
                            }
                            HoverHandler {
                                onHoveredChanged: root.hoveredThread = hovered ? thread.index : (root.hoveredThread === thread.index ? -1 : root.hoveredThread)
                            }
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: thread.index
                            font.pixelSize: 9
                            color: root.hoveredThread === thread.index ? Theme.orange : Theme.g25
                        }
                    }
                }
            }

            Readout {
                visible: root.hoveredThread >= 0
                z: 10
                y: -height - 6
                x: {
                    const w = threads.width / Math.max(1, Cpu.coreUsage.length);
                    return Math.max(-10, Math.min(parent.width - width + 10, (root.hoveredThread + 0.5) * w - width / 2));
                }
                title: "thread " + root.hoveredThread
                rows: root.hoveredThread < 0 ? [] : [["load", (Cpu.coreUsage[root.hoveredThread] ?? 0).toFixed(0) + "%"], ["clock", ((Cpu.coreMhz[root.hoveredThread] ?? 0) / 1000).toFixed(2) + " GHz"]]
            }
        }

        Section {
            title: "TOP PROCESSES"
        }

        Repeater {
            model: Processes.list

            delegate: ProcRow {
                required property var modelData
                name: modelData.name
                sub: String(modelData.pid)
                fraction: modelData.cpu / 100
                value: modelData.cpu.toFixed(1) + "%"
                armed: root.armed === String(modelData.pid)
                onArm: {
                    root.armed = String(modelData.pid);
                    disarm.restart();
                }
                onKill: {
                    root.armed = "";
                    Processes.kill(modelData.pid);
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 8
            visible: Caps.monitor !== ""

            Item {
                Layout.fillWidth: true
            }
            FlatButton {
                text: "OPEN " + Caps.monitor.toUpperCase() + " ↗"
                onClicked: {
                    Caps.inTerminal([Caps.monitor]);
                    root.dismissed();
                }
            }
        }
    }
}
