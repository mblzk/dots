import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.popups

PanelWindow {
    id: bar

    required property ShellScreen modelData
    readonly property bool focused: Hyprland.focusedMonitor?.name === screen.name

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

    CalendarPopup {
        target: clock
        keepOpenFor: [bar]
        open: Popups.open === "calendar" && bar.focused
        onDismissed: Popups.open = ""
    }

    CpuPopup {
        target: status.cpuItem
        keepOpenFor: [bar]
        open: Popups.open === "cpu" && bar.focused
        onDismissed: Popups.open = ""
    }
}
