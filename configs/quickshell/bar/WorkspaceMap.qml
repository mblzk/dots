import QtQuick
import Quickshell.Hyprland
import qs
import qs.components

// A workspace's windows drawn to scale on its monitor, from the positions Hyprland reports.
Item {
    id: root

    required property HyprlandWorkspace workspace
    readonly property var screenBox: {
        const m = workspace?.monitor;
        if (!m)
            return null;
        // Hyprland gives the panel's own resolution; a rotated monitor swaps the two.
        const turned = (m.lastIpcObject?.transform ?? 0) % 2 === 1;
        return {
            x: m.x,
            y: m.y,
            width: (turned ? m.height : m.width) / m.scale,
            height: (turned ? m.width : m.height) / m.scale
        };
    }
    readonly property real factor: screenBox ? width / screenBox.width : 0
    // Tiled below floating below fullscreen; within a tab group only the visible tab.
    readonly property var windows: (workspace?.toplevels.values ?? []).map(t => t.lastIpcObject).filter(w => w?.at && w?.size && !w.hidden).sort((a, b) => rank(a) - rank(b) || b.focusHistoryID - a.focusHistoryID)
    readonly property int lastFocused: Math.min(...windows.map(w => w.focusHistoryID))

    function rank(w) {
        return w.fullscreen ? 2 : w.floating ? 1 : 0;
    }

    visible: screenBox !== null && windows.length > 0
    implicitWidth: 224
    implicitHeight: screenBox ? Math.round(screenBox.height * factor) : 0
    clip: true

    Rectangle {
        anchors.fill: parent
        color: Theme.g04
    }

    Repeater {
        model: root.windows

        delegate: Rectangle {
            required property var modelData

            x: Math.round((modelData.at[0] - (root.screenBox?.x ?? 0)) * root.factor)
            y: Math.round((modelData.at[1] - (root.screenBox?.y ?? 0)) * root.factor)
            width: Math.max(3, Math.round(modelData.size[0] * root.factor))
            height: Math.max(3, Math.round(modelData.size[1] * root.factor))
            color: Theme.lblack
            border.width: 1
            border.color: modelData.focusHistoryID === root.lastFocused ? Theme.orange : Theme.g25

            Label {
                anchors.fill: parent
                anchors.margins: 5
                visible: parent.width > 34 && parent.height > 22
                horizontalAlignment: Text.AlignHCenter
                // org.mozilla.firefox reads better as firefox.
                text: (parent.modelData.class || parent.modelData.title || "?").split(".").pop()
                font.pixelSize: Theme.smallSize
                color: Theme.g90
                elide: Text.ElideRight
            }
        }
    }
}
