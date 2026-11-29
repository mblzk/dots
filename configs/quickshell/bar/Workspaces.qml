import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import qs
import qs.components

Item {
    id: root

    function goTo(target) {
        // Lua-mode Hyprland rejects the legacy "workspace N" dispatcher syntax.
        Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.focus({ workspace = ${JSON.stringify(target)} })` : `workspace ${target}`);
    }

    implicitWidth: row.implicitWidth + 8
    implicitHeight: Theme.barHeight

    MouseArea {
        anchors.fill: parent
        onWheel: w => {
            if (w.angleDelta.y !== 0)
                root.goTo(w.angleDelta.y > 0 ? "e-1" : "e+1");
        }
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        spacing: 1

        Repeater {
            model: 10

            delegate: Rectangle {
                id: button

                required property int index
                readonly property int wsId: index + 1
                readonly property var ws: Hyprland.workspaces.values.find(w => w.id === wsId) ?? null
                readonly property bool active: Hyprland.focusedWorkspace?.id === wsId
                readonly property bool occupied: (ws?.toplevels.values.length ?? 0) > 0
                readonly property color fg: active ? Theme.orange : hover.containsMouse ? Theme.alpha(Theme.gray, occupied ? 1 : 0.8) : Theme.alpha(Theme.gray, occupied ? 0.7 : 0.4)

                Layout.fillHeight: true
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                implicitWidth: Math.max(label.implicitWidth, 10) + 8
                radius: Theme.radius
                color: !hover.containsMouse ? "transparent" : Theme.alpha(active ? Theme.orange : Theme.gray, active ? 0.08 : 0.05)

                Behavior on color {
                    ColorAnimation {
                        duration: 200
                    }
                }

                Column {
                    anchors.centerIn: parent

                    Label {
                        id: label
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: button.ws?.name ?? button.wsId
                        color: button.fg
                        font.pixelSize: button.active ? 14 : 13
                        font.bold: button.active
                    }

                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "●"
                        opacity: button.occupied ? 1 : 0
                        color: button.active ? Theme.orange : Theme.alpha(Theme.gray, 0.5)
                        font.pixelSize: button.active ? 7 : 6
                    }
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goTo(button.wsId)
                    onWheel: w => {
                        if (w.angleDelta.y !== 0)
                            root.goTo(w.angleDelta.y > 0 ? "e-1" : "e+1");
                    }
                }
            }
        }
    }
}
