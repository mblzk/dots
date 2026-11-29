import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs

PopupWindow {
    id: root

    required property Item target
    // Clicks on these windows (e.g. the bar) don't dismiss the popup, so its toggle button works.
    property var keepOpenFor: []
    property bool open: false
    default property alias content: box.data
    readonly property int padding: 16

    signal dismissed

    anchor.item: target
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    visible: open
    implicitWidth: box.implicitWidth + 2 * padding
    implicitHeight: box.implicitHeight + 2 * padding
    color: "transparent"

    HyprlandFocusGrab {
        windows: [root].concat(root.keepOpenFor)
        active: root.visible
        onCleared: root.dismissed()
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.black
        radius: 12
        border.width: 2
        border.color: Theme.alpha(Theme.orange, 0.25)

        Item {
            id: box
            x: root.padding
            y: root.padding
            implicitWidth: childrenRect.width
            implicitHeight: childrenRect.height
        }
    }
}
