import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

BarPopup {
    id: root

    component SectionTitle: Label {
        font.pixelSize: 11
        color: Theme.alpha(Theme.gray, 0.45)
    }

    component Divider: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.alpha(Theme.gray, 0.08)
    }

    component UsageBar: Rectangle {
        property real value: 0
        property color fill: value > 70 ? Theme.red : value > 40 ? Theme.orange : Theme.green

        Layout.fillWidth: true
        implicitHeight: 8
        radius: 3
        color: Theme.alpha(Theme.gray, 0.08)

        Rectangle {
            width: parent.width * Math.min(Math.max(parent.value, 0), 100) / 100
            height: parent.height
            radius: 3
            color: parent.fill
        }
    }

    component HeaderStat: ColumnLayout {
        property alias value: v.text
        property alias valueColor: v.color
        property alias caption: c.text

        Layout.fillWidth: true
        Layout.preferredWidth: 550 / 3
        spacing: 2

        Label {
            id: v
            Layout.alignment: Qt.AlignHCenter
            font.pixelSize: 26
            font.bold: true
        }
        Label {
            id: c
            Layout.alignment: Qt.AlignHCenter
            font.pixelSize: 10
            color: Theme.alpha(Theme.gray, 0.4)
        }
    }

    component BarRow: RowLayout {
        property alias label: l.text
        property alias detail: d.text
        property alias value: bar.value
        property alias fill: bar.fill
        property alias percent: p.text

        Layout.fillWidth: true
        spacing: 8

        Label {
            id: l
            Layout.preferredWidth: 50
            font.pixelSize: 13
            color: Theme.alpha(Theme.gray, 0.7)
        }
        Label {
            id: d
            Layout.preferredWidth: 45
            visible: text !== ""
            font.pixelSize: 11
            color: Theme.alpha(Theme.gray, 0.35)
        }
        UsageBar {
            id: bar
        }
        Label {
            id: p
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 13
            font.bold: true
        }
    }

    ColumnLayout {
        width: 550
        spacing: 10

        RowLayout {
            Layout.fillWidth: true

            HeaderStat {
                value: "\u{F035B} " + Math.round(Cpu.usage) + "%"
                valueColor: Theme.orange
                caption: "CPU Usage"
            }
            HeaderStat {
                value: Cpu.temp < 0 ? "N/A" : Math.round(Cpu.temp) + "°C"
                valueColor: Cpu.temp < 0 ? Theme.gray : Cpu.temp > 80 ? Theme.red : Cpu.temp > 60 ? Theme.orange : Theme.green
                caption: "Temperature"
            }
            HeaderStat {
                value: (Cpu.avgMhz / 1000).toFixed(2) + " GHz"
                caption: "Avg Frequency"
            }
        }

        Divider {}

        SectionTitle {
            text: "Per-Core Usage"
        }
        Repeater {
            model: Cpu.coreUsage.length

            delegate: BarRow {
                required property int index
                label: "cpu" + index
                detail: ((Cpu.coreMhz[index] ?? 0) / 1000).toFixed(1) + "G"
                value: Cpu.coreUsage[index] ?? 0
                percent: Math.round(Cpu.coreUsage[index] ?? 0) + "%"
            }
        }

        Divider {}

        SectionTitle {
            text: "Memory"
        }
        BarRow {
            label: "RAM"
            value: Memory.usedPercent
            fill: Theme.orange
            percent: Math.round(Memory.usedPercent) + "%"
        }
        Label {
            Layout.leftMargin: 58
            font.pixelSize: 11
            color: Theme.alpha(Theme.gray, 0.4)
            text: `${(Memory.used / 1073741824).toFixed(1)} GiB / ${(Memory.total / 1073741824).toFixed(1)} GiB`
        }
        BarRow {
            visible: Memory.swapTotal > 0
            label: "Swap"
            value: Memory.swapPercent
            fill: Theme.alpha(Theme.orange, 0.55)
            percent: Math.round(Memory.swapPercent) + "%"
        }

        Divider {}

        SectionTitle {
            text: "Top Processes"
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            rowSpacing: 6

            Repeater {
                model: ["NAME", "CPU%", "MEM%"]

                delegate: Label {
                    required property string modelData
                    required property int index
                    Layout.fillWidth: index === 0
                    Layout.preferredWidth: index === 0 ? -1 : 100
                    horizontalAlignment: index === 0 ? Text.AlignLeft : Text.AlignRight
                    font.pixelSize: 10
                    color: Theme.alpha(Theme.gray, 0.3)
                    text: modelData
                }
            }

            Repeater {
                model: Processes.list.length * 3

                delegate: Label {
                    required property int index
                    readonly property int row: Math.floor(index / 3)
                    readonly property int col: index % 3
                    readonly property var proc: Processes.list[row]

                    Layout.fillWidth: col === 0
                    Layout.preferredWidth: col === 0 ? -1 : 100
                    horizontalAlignment: col === 0 ? Text.AlignLeft : Text.AlignRight
                    elide: Text.ElideRight
                    font.pixelSize: 13
                    font.bold: row === 0
                    color: row === 0 ? Theme.orange : Theme.alpha(Theme.gray, 0.7)
                    text: !proc ? "" : col === 0 ? proc.name : col === 1 ? proc.cpu.toFixed(1) + "%" : proc.mem.toFixed(1) + "%"
                }
            }
        }

        Divider {}

        SectionTitle {
            text: `CPU History (${Cpu.historyLength}s)`
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 130
            radius: 6
            color: Theme.alpha(Theme.lblack, 0.5)

            Canvas {
                id: graph
                anchors.fill: parent
                anchors.margins: 4

                Connections {
                    target: Cpu
                    function onHistoryChanged() {
                        if (root.visible)
                            graph.requestPaint();
                    }
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const h = Cpu.history;
                    if (h.length < 2)
                        return;
                    const step = width / (Cpu.historyLength - 1);
                    const x0 = width - (h.length - 1) * step;
                    const y = v => height - height * v / 100;
                    ctx.beginPath();
                    ctx.moveTo(x0, y(h[0]));
                    for (let i = 1; i < h.length; i++)
                        ctx.lineTo(x0 + i * step, y(h[i]));
                    ctx.strokeStyle = Theme.orange;
                    ctx.lineWidth = 1.5;
                    ctx.stroke();
                    ctx.lineTo(width, height);
                    ctx.lineTo(x0, height);
                    ctx.closePath();
                    ctx.fillStyle = Theme.alpha(Theme.orange, 0.15);
                    ctx.fill();
                }
            }
        }
    }
}
