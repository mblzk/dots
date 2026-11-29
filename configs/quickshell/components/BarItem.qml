import QtQuick
import QtQuick.Layouts
import qs

Rectangle {
    id: root

    default property alias content: row.data
    property int minWidth: 0
    property string tooltip: ""
    property bool clickable: false
    readonly property alias hovered: mouse.containsMouse

    signal clicked(int button)
    signal scrolled(int delta)

    implicitWidth: Math.max(minWidth, row.implicitWidth + 20)
    implicitHeight: Theme.barHeight
    color: Theme.lblack
    radius: Theme.radius
    border.width: 2
    border.color: mouse.containsMouse ? Theme.alpha(Theme.orange, 0.5) : Theme.alpha(Theme.gray, 0.15)

    Behavior on border.color {
        ColorAnimation {
            duration: 300
        }
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: Theme.spacing
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: e => root.clicked(e.button)
        onWheel: w => root.scrolled(w.angleDelta.y)
    }

    Tooltip {
        target: root
        text: root.tooltip
        shown: mouse.containsMouse
    }
}
