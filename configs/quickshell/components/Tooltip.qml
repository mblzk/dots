import QtQuick
import Quickshell
import qs

PopupWindow {
    id: root

    required property Item target
    property string text
    property bool shown

    anchor.item: target
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    visible: delay.ready && shown && text !== ""
    implicitWidth: label.implicitWidth + 16
    implicitHeight: label.implicitHeight + 16
    color: "transparent"

    onShownChanged: {
        delay.ready = false;
        if (shown)
            delay.restart();
    }

    Timer {
        id: delay
        property bool ready: false
        interval: 400
        onTriggered: ready = true
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.black
        radius: Theme.radius

        Label {
            id: label
            anchors.centerIn: parent
            text: root.text
            font.pixelSize: 14
        }
    }
}
