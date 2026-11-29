import QtQuick
import qs

// The observatory's panel: a faint surface with corner ticks, so it recedes into the
// wallpaper instead of sitting on it like the dropdowns do.
Item {
    id: root

    default property alias content: box.data
    property real padding: 18

    implicitWidth: box.implicitWidth + 2 * padding
    implicitHeight: box.implicitHeight + 14 + 16

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(4 / 255, 7 / 255, 15 / 255, 0.3)
    }

    Repeater {
        model: [[0, 0, 8, 1], [0, 0, 1, 8], [root.width - 8, 0, 8, 1], [root.width - 1, 0, 1, 8], [0, root.height - 1, 8, 1], [0, root.height - 8, 1, 8], [root.width - 8, root.height - 1, 8, 1], [root.width - 1, root.height - 8, 1, 8]]

        delegate: Rectangle {
            required property var modelData
            x: modelData[0]
            y: modelData[1]
            width: modelData[2]
            height: modelData[3]
            color: Theme.alpha(Theme.orange, 0.32)
        }
    }

    Item {
        id: box
        x: root.padding
        y: 14
        width: root.width - 2 * root.padding
        implicitWidth: childrenRect.width
        implicitHeight: childrenRect.height
    }
}
