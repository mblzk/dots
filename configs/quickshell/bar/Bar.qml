import QtQuick
import Quickshell
import qs
import qs.popups
import qs.services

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

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Theme.barBg
            }
            GradientStop {
                position: 1
                color: Qt.rgba(5 / 255, 9 / 255, 19 / 255, 0.9)
            }
        }
    }

    Horizon {
        opacity: Level.shown && Level.screen === bar.screen.name ? 0 : 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
    }

    Workspaces {
        screen: bar.screen
        anchors.left: parent.left
        anchors.leftMargin: 4
        anchors.verticalCenter: parent.verticalCenter
    }

    Clock {
        id: clock
        anchors.centerIn: parent
        open: Popups.isOpen("calendar", bar.screen.name)
        onClicked: Popups.toggle("calendar", bar.screen.name)
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Tray {
            anchors.verticalCenter: parent.verticalCenter
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 12
            color: Theme.g12
        }

        StatusItems {
            id: status
            screenName: bar.screen.name
            onToggle: name => Popups.toggle(name, bar.screen.name)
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

    MemPopup {
        screen: bar.screen
        target: status.memItem
        keepOpenFor: [bar]
        open: Popups.isOpen("mem", bar.screen.name)
        onDismissed: Popups.dismiss("mem")
    }

    NetPopup {
        screen: bar.screen
        target: status.netItem
        keepOpenFor: [bar]
        open: Popups.isOpen("net", bar.screen.name)
        onDismissed: Popups.dismiss("net")
    }

    PwrPopup {
        screen: bar.screen
        target: status.pwrItem
        keepOpenFor: [bar]
        open: Popups.isOpen("pwr", bar.screen.name)
        onDismissed: Popups.dismiss("pwr")
    }

    NoticesPopup {
        screen: bar.screen
        target: status.noticesItem
        keepOpenFor: [bar]
        open: Popups.isOpen("notices", bar.screen.name)
        onDismissed: Popups.dismiss("notices")
    }

    NoticeStack {
        screen: bar.screen
        target: status.noticesItem
    }

    LevelLine {
        screen: bar.screen
        screenName: bar.modelData.name
    }
}
