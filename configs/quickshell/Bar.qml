import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs
import qs.services

PanelWindow {
    id: root

    required property ShellScreen modelData
    readonly property int activeId: Hyprland.monitorFor(modelData)?.activeWorkspace?.id ?? 0
    readonly property bool levelShown: Level.shown && Level.screen === modelData.name

    signal powerClicked

    screen: modelData
    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: Theme.barHeight
    color: Theme.background

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Row {
        anchors.left: parent.left
        height: parent.height

        Repeater {
            model: ScriptModel {
                values: Hyprland.workspaces.values.filter(w => w.id > 0).map(w => w.id).sort((a, b) => a - b)
            }

            delegate: Rectangle {
                id: workspace

                required property int modelData

                width: height
                height: root.height
                color: modelData === root.activeId ? Theme.raised : "transparent"

                Label {
                    anchors.centerIn: parent
                    text: workspace.modelData
                    color: workspace.modelData === root.activeId ? Theme.accent : Theme.dim
                }
                TapHandler {
                    onTapped: Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.focus({ workspace = ${workspace.modelData} })` : `workspace ${workspace.modelData}`)
                }
            }
        }
    }

    Label {
        anchors.centerIn: parent
        text: !root.levelShown ? clock.date.toLocaleString(Qt.locale("en_GB"), "ddd d MMM  HH:mm") : Level.name === "Muted" ? "Muted" : `${Level.name} ${Level.percent}%`
        color: root.levelShown ? Theme.accent : Theme.text
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 16

        Repeater {
            model: SystemTray.items

            delegate: MouseArea {
                id: item

                required property SystemTrayItem modelData

                anchors.verticalCenter: parent?.verticalCenter
                width: 16
                height: 16
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: e => {
                    if (e.button === Qt.LeftButton && !modelData.onlyMenu)
                        modelData.activate();
                    else if (modelData.hasMenu)
                        menu.open();
                }

                IconImage {
                    anchors.fill: parent
                    source: item.modelData.icon
                }
                QsMenuAnchor {
                    id: menu
                    menu: item.modelData.menu
                    anchor.item: item
                    anchor.edges: Edges.Bottom
                    anchor.gravity: Edges.Bottom
                }
            }
        }
        Label {
            text: Net.connected ? Net.ssid || Net.iface : "offline"
            color: Net.connected ? Theme.text : Theme.alert
        }
        Label {
            readonly property var audio: Pipewire.defaultAudioSink?.audio ?? null

            visible: audio !== null
            text: audio?.muted ? "muted" : `vol ${Math.round((audio?.volume ?? 0) * 100)}%`
        }
        Label {
            visible: Battery.available
            text: `bat ${Battery.percent}%${Battery.charging ? "+" : ""}`
            color: Battery.low ? Theme.alert : Theme.text
        }
        Label {
            text: "power"
            color: Theme.dim

            TapHandler {
                onTapped: root.powerClicked()
            }
        }
    }
}
