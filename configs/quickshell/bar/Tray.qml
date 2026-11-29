import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.components

RowLayout {
    spacing: 8

    Repeater {
        model: SystemTray.items

        delegate: MouseArea {
            id: item

            required property SystemTrayItem modelData

            implicitWidth: 18
            implicitHeight: 18
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: e => {
                if (e.button === Qt.MiddleButton)
                    modelData.secondaryActivate();
                else if (e.button === Qt.RightButton || modelData.onlyMenu)
                    modelData.hasMenu && menu.open();
                else
                    modelData.activate();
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

            Tooltip {
                target: item
                text: item.modelData.tooltipTitle || item.modelData.title
                shown: item.containsMouse
            }
        }
    }
}
