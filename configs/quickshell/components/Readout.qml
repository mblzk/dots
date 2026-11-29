import QtQuick
import QtQuick.Layouts
import qs

// The exact-value box shown while hovering a chart or a hoverable bar.
Rectangle {
    id: root

    property string title: ""
    // [[label, value, swatchColor?], ...]
    property var rows: []

    implicitWidth: Math.max(120, col.implicitWidth + 18)
    implicitHeight: col.implicitHeight + 13
    color: Theme.readoutBg
    border.width: 1
    border.color: Theme.g12

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.alpha(Theme.orange, 0.6)
    }

    ColumnLayout {
        id: col
        x: 9
        y: 6
        width: root.width - 18
        spacing: 1

        Label {
            visible: root.title !== ""
            text: root.title
            color: Theme.g45
            font.pixelSize: Theme.headerSize
            Layout.bottomMargin: 2
        }

        Repeater {
            model: root.rows

            delegate: RowLayout {
                required property var modelData

                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    visible: !!parent.modelData[2]
                    implicitWidth: 7
                    implicitHeight: 7
                    color: parent.modelData[2] ?? "transparent"
                }
                Label {
                    Layout.fillWidth: true
                    Layout.rightMargin: 12
                    text: parent.modelData[0]
                    color: Theme.g70
                    font.pixelSize: Theme.smallSize
                }
                Label {
                    text: parent.modelData[1]
                    color: Theme.gray
                    font.pixelSize: Theme.smallSize
                    font.features: ({ "tnum": 1 })
                }
            }
        }
    }
}
