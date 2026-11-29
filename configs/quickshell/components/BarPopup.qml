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
    // "right": the panel's right edge lines up with the target's; "center": centred under it.
    property string align: "right"
    property int panelWidth: Theme.panelWidth
    default property alias content: box.data
    readonly property int padding: Theme.panelPadding

    signal dismissed

    function _targetX() {
        return target.mapToItem(null, 0, 0).x;
    }

    function _left() {
        const tx = _targetX();
        const x = align === "center" ? tx + target.width / 2 - implicitWidth / 2 : tx + target.width - implicitWidth;
        return Math.round(Math.max(9, Math.min(x, screen.width - implicitWidth - 9)));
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
        left: open ? _left() : 0
    }
    visible: open
    implicitWidth: panelWidth
    implicitHeight: box.implicitHeight + 14 + 16
    color: "transparent"

    HyprlandFocusGrab {
        windows: [root].concat(root.keepOpenFor)
        active: root.visible
        onCleared: root.dismissed()
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.panelBg

        Rectangle {
            width: 1
            height: parent.height
            color: Theme.g07
        }
        Rectangle {
            x: parent.width - 1
            width: 1
            height: parent.height
            color: Theme.g07
        }
        Rectangle {
            y: parent.height - 1
            width: parent.width
            height: 1
            color: Theme.g07
        }

        // Corner ticks, bottom-left and bottom-right.
        Repeater {
            model: [[0, parent.height - 1, 8, 1], [0, parent.height - 8, 1, 8], [parent.width - 8, parent.height - 1, 8, 1], [parent.width - 1, parent.height - 8, 1, 8]]

            delegate: Rectangle {
                required property var modelData
                x: modelData[0]
                y: modelData[1]
                width: modelData[2]
                height: modelData[3]
                color: Theme.alpha(Theme.orange, 0.5)
            }
        }

        // Connector: continues the bar item's open underline into the panel's top edge.
        Rectangle {
            x: root.open ? root._targetX() - root.margins.left : 0
            width: root.target.width
            height: 1
            color: Theme.orange
        }

        Item {
            id: box
            x: root.padding
            y: 14
            width: root.panelWidth - 2 * root.padding
            implicitHeight: childrenRect.height
        }
    }
}
