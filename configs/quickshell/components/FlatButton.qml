import QtQuick
import qs

Rectangle {
    id: root

    property string text
    property color tint: Theme.orange

    signal clicked

    implicitWidth: label.implicitWidth + 18
    implicitHeight: label.implicitHeight + 6
    color: "transparent"
    border.width: 1
    border.color: mouse.containsMouse ? Theme.alpha(tint, 0.3) : Theme.g12

    Label {
        id: label
        anchors.centerIn: parent
        text: root.text
        font.pixelSize: Theme.headerSize
        font.letterSpacing: 1.4
        color: mouse.containsMouse ? root.tint : Theme.g45
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
