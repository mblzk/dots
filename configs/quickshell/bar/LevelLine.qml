import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// The level as a line along the bar's lower edge, with its value under the end of it. Its own
// surface on the overlay layer, so it also shows over a full-screen window.
PanelWindow {
    id: root

    required property string screenName
    readonly property bool shown: Level.shown && Level.screen === screenName
    readonly property real end: width * line.level

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-level"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        left: true
        right: true
    }
    margins.top: Theme.barHeight - 2
    implicitHeight: 40
    visible: shown || content.opacity > 0
    color: "transparent"
    mask: Region {}

    Item {
        id: content
        anchors.fill: parent
        opacity: root.shown ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: 200
            }
        }

        Rectangle {
            width: parent.width
            height: 2
            color: Theme.lblack
        }
        Rectangle {
            id: line
            property real level: Level.percent / 100
            width: root.end
            height: 2
            color: Theme.g90

            Behavior on level {
                NumberAnimation {
                    duration: 110
                    easing.type: Easing.OutQuad
                }
            }
        }
        Rectangle {
            x: Math.round(Math.max(9, Math.min(root.width - width - 9, root.end - width / 2)))
            y: 9
            implicitWidth: label.implicitWidth + 20
            implicitHeight: label.implicitHeight + 9
            color: Theme.readoutBg
            border.width: 1
            border.color: Theme.g12

            Label {
                id: label
                anchors.centerIn: parent
                text: Level.name === "Muted" ? "Muted" : `${Level.name} ${Level.percent}%`
            }
        }
    }
}
