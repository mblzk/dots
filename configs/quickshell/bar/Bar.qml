import QtQuick
import Quickshell
import qs
import qs.popups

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
        onClicked: Popups.toggle("calendar", bar.screen.name)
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
            onToggleCpu: Popups.toggle("cpu", bar.screen.name)
        }
    }

    CalendarPopup {
        screen: bar.screen
        target: clock
        keepOpenFor: [bar]
        open: Popups.isOpen("calendar", bar.screen.name)
        onDismissed: Popups.dismiss("calendar")
    }

    CpuPopup {
        screen: bar.screen
        target: status.cpuItem
        keepOpenFor: [bar]
        open: Popups.isOpen("cpu", bar.screen.name)
        onDismissed: Popups.dismiss("cpu")
    }
}
