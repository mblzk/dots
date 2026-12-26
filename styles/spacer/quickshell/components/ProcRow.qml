import QtQuick
import QtQuick.Layouts
import qs

// One process (or app group): name, share bar, value, and a two-click kill. The armed
// state lives with the owner, keyed by pid or name, because the list is rebuilt every refresh.
RowLayout {
    id: root

    property string name
    property string sub
    property real fraction
    property string value
    property bool armed: false

    signal arm
    signal kill

    Layout.fillWidth: true
    spacing: 10

    // The name column takes whatever the fixed columns leave and may shrink to nothing:
    // a Text's natural width is otherwise its minimum, and a long kernel-thread name
    // (kworker/u16:2-events_power_efficient) pushed the row out of the panel.
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.minimumWidth: 0
        spacing: 5

        Label {
            Layout.alignment: Qt.AlignBaseline
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.maximumWidth: implicitWidth
            text: root.name
            color: Theme.g70
            elide: Text.ElideRight
        }
        Label {
            Layout.alignment: Qt.AlignBaseline
            text: root.sub
            color: Theme.g25
            font.pixelSize: Theme.labelSize + 1
        }
        Item {
            Layout.fillWidth: true
        }
    }
    Rectangle {
        implicitWidth: 80
        implicitHeight: 3
        color: Theme.g07

        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, root.fraction))
            height: parent.height
            color: Theme.g45
        }
    }
    Label {
        Layout.preferredWidth: 58
        horizontalAlignment: Text.AlignRight
        text: root.value
        color: Theme.g90
    }
    Label {
        Layout.preferredWidth: 66
        horizontalAlignment: Text.AlignRight
        text: root.armed ? "CONFIRM" : "✕ KILL"
        font.pixelSize: Theme.headerSize
        font.letterSpacing: 1
        color: root.armed || killMouse.containsMouse ? Theme.red : Theme.g25
        opacity: root.armed || rowHover.hovered ? 1 : 0

        MouseArea {
            id: killMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (root.armed)
                    root.kill();
                else
                    root.arm();
            }
        }
    }

    HoverHandler {
        id: rowHover
    }
}
