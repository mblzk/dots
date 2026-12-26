import QtQuick
import qs

// Acts only after being held for `duration` ms; the fill shows progress. A press shorter
// than 400 ms shakes the label, which teaches the hold without any explanatory text.
Rectangle {
    id: root

    property string text
    property color tint: Theme.red
    property int duration: 1500

    signal triggered

    implicitWidth: label.implicitWidth + 24
    implicitHeight: label.implicitHeight + 14
    color: "transparent"
    border.width: 1
    border.color: Theme.alpha(tint, 0.4)
    clip: true

    Rectangle {
        id: fill
        height: parent.height
        width: 0
        color: Theme.alpha(root.tint, 0.22)
    }

    NumberAnimation {
        id: grow
        target: fill
        property: "width"
        from: 0
        to: root.width
        duration: root.duration
        onFinished: {
            fill.width = 0;
            root.triggered();
        }
    }

    Label {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.tint
        font.pixelSize: Theme.headerSize
        font.letterSpacing: 2

        SequentialAnimation on anchors.horizontalCenterOffset {
            id: nudge
            running: false
            NumberAnimation { to: -3; duration: 80 }
            NumberAnimation { to: 3; duration: 120 }
            NumberAnimation { to: 0; duration: 80 }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        property real pressedAt: 0
        onPressed: {
            pressedAt = Date.now();
            grow.restart();
        }
        onReleased: {
            if (!grow.running)
                return;
            grow.stop();
            fill.width = 0;
            if (Date.now() - pressedAt < 400)
                nudge.restart();
        }
        onCanceled: {
            grow.stop();
            fill.width = 0;
        }
    }
}
