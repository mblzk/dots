import QtQuick
import QtQuick.Layouts
import qs

// Small bordered toggle group; `current` is one of `options`.
RowLayout {
    id: root

    property var options: []
    property string current
    property var labels: ({})

    signal picked(string value)

    spacing: 2

    Repeater {
        model: root.options

        delegate: Rectangle {
            id: tab

            required property string modelData
            readonly property bool on: modelData === root.current

            implicitWidth: label.implicitWidth + 14
            implicitHeight: label.implicitHeight + 2
            color: on ? Theme.alpha(Theme.orange, 0.12) : "transparent"
            border.width: 1
            border.color: on ? Theme.alpha(Theme.orange, 0.3) : "transparent"

            Label {
                id: label
                anchors.centerIn: parent
                text: root.labels[tab.modelData] ?? tab.modelData
                font.pixelSize: Theme.headerSize
                color: tab.on ? Theme.orange : mouse.containsMouse ? Theme.gray : Theme.g45
            }
            MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.picked(tab.modelData)
            }
        }
    }
}
