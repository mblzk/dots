import QtQuick
import Quickshell
import qs

PanelWindow {
    id: bar

    required property ShellScreen modelData

    screen: modelData
    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: Theme.barHeight
    color: "transparent"

    Workspaces {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
    }

    Clock {
        id: clock
        anchors.centerIn: parent
    }

    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacing

        Tray {
            anchors.verticalCenter: parent.verticalCenter
        }

        StatusItems {
            id: status
        }
    }
}
