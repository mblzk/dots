import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs

// A layer-shell window rather than a PopupWindow: HyprlandFocusGrab does not whitelist
// xdg_popup surfaces, so a grabbed PopupWindow never receives pointer input.
PanelWindow {
    id: root

    required property Item target
    // Clicks on these windows (e.g. the bar) don't dismiss the popup, so its toggle button works.
    property var keepOpenFor: []
    property bool open: false
    default property alias content: box.data
    readonly property int padding: 16

    signal dismissed

    function centeredX() {
        const x = target.mapToItem(null, 0, 0).x + target.width / 2 - implicitWidth / 2;
        return Math.round(Math.max(0, Math.min(x, screen.width - implicitWidth)));
    }

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell-popup"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        left: true
    }
    margins {
        top: Theme.barHeight
        // Re-evaluated on open; mapToItem is not reactive.
        left: open ? centeredX() : 0
    }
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
