import QtQuick
import QtQuick.Layouts
import qs

// A flat bar item: optional small-caps label, content, hover tint, and an orange underline
// while its panel is open.
Item {
    id: root

    default property alias content: row.data
    property string label: ""
    property string tooltip: ""
    property bool clickable: false
    property bool open: false
    readonly property alias hovered: mouse.containsMouse

    signal clicked(int button)
    signal scrolled(int delta)

    implicitWidth: row.implicitWidth + 20
    implicitHeight: Theme.barHeight

    Rectangle {
        anchors.fill: parent
        color: mouse.containsMouse ? Theme.g04 : "transparent"
    }

    // Below the content, so charts inside the item still get hover.
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: e => root.clicked(e.button)
        onWheel: w => root.scrolled(w.angleDelta.y)
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 7

        Label {
            visible: root.label !== ""
            text: root.label
            font.pixelSize: Theme.labelSize
            font.letterSpacing: 1.8
            color: root.open ? Theme.orange : Theme.g45
        }
    }

    Rectangle {
        visible: root.open
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        z: 2
        color: Theme.orange
    }

    Tooltip {
        target: root
        text: root.tooltip
        shown: mouse.containsMouse
    }
}
