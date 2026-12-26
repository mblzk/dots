import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services

// Notifications as cards in the upper right corner. A click opens one, a right click dismisses it.
PanelWindow {
    id: root

    required property ShellScreen modelData
    readonly property bool shown: Notices.live.length > 0 && Notices.screen === modelData.name

    screen: modelData
    visible: shown
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-notices"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        right: true
    }
    margins {
        top: Theme.barHeight + 8
        right: 8
    }
    implicitWidth: 380
    implicitHeight: Math.max(1, cards.implicitHeight)
    color: "transparent"

    Column {
        id: cards
        width: parent.width
        spacing: 8

        Repeater {
            // Keeps the other cards as they are when one comes or goes.
            model: ScriptModel {
                values: root.shown ? Notices.live : []
            }

            delegate: Rectangle {
                id: card

                required property var modelData

                width: cards.width
                height: content.implicitHeight + 20
                opacity: modelData.closing ? 0 : 1
                enabled: !modelData.closing
                color: Theme.background
                border.width: 1
                border.color: modelData.critical ? Theme.alert : Theme.raised

                HoverHandler {
                    onHoveredChanged: card.modelData.pointedAt = hovered
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: e => e.button === Qt.RightButton ? Notices.dismiss(card.modelData) : Notices.open(card.modelData)
                }

                Column {
                    id: content
                    x: 12
                    y: 10
                    width: parent.width - 24
                    spacing: 4

                    Label {
                        width: parent.width
                        text: card.modelData.app + (card.modelData.count > 1 ? `  ×${card.modelData.count}` : "") + (card.modelData.value >= 0 ? `  ${card.modelData.value}%` : "")
                        color: Theme.dim
                        font.pixelSize: Theme.smallSize
                        maximumLineCount: 1
                        elide: Text.ElideRight
                    }
                    Label {
                        width: parent.width
                        text: card.modelData.summary
                        color: Theme.accent
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Label {
                        width: parent.width
                        visible: text !== ""
                        text: card.modelData.body
                        wrapMode: Text.Wrap
                        maximumLineCount: 6
                        elide: Text.ElideRight
                    }
                    Flow {
                        width: parent.width
                        visible: card.modelData.actions.length > 0
                        topPadding: 4
                        spacing: 6

                        Repeater {
                            model: card.modelData.actions.slice(0, 4)

                            delegate: Button {
                                required property var modelData

                                width: Math.min(implicitWidth, content.width)
                                text: modelData.text
                                onClicked: Notices.act(card.modelData, modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
