import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// The desktop layer shown on a screen whose workspace is empty: clock, calendar, system
// and journal. Fully unmapped while any window is open there, so it costs nothing then.
PanelWindow {
    id: root

    required property ShellScreen modelData
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)
    readonly property bool empty: monitor?.activeWorkspace ? monitor.activeWorkspace.toplevels.values.length === 0 : false
    readonly property real sideWidth: Math.min(480, (width - 340 - 4 * 48) / 2)
    property real level: empty ? 1 : 0

    Behavior on level {
        NumberAnimation {
            duration: 500
        }
    }

    screen: modelData
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "quickshell-observatory"
    exclusionMode: ExclusionMode.Normal
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    visible: level > 0
    // Input only over the panels; the power button on the background layer stays clickable.
    mask: Region {
        Region {
            item: system
        }
        Region {
            item: calendar
        }
        Region {
            item: journal
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Item {
        anchors.fill: parent
        opacity: root.level

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 52
            spacing: 12

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatTime(clock.date, "HH:mm")
                font.pixelSize: 112
                font.weight: Font.ExtraLight
                font.letterSpacing: -3
                color: Theme.alpha(Theme.gray, 0.92)
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: clock.date.toLocaleString(Qt.locale("en_GB"), "dddd · d MMMM").toUpperCase()
                font.pixelSize: 13
                font.letterSpacing: 5.5
                color: Theme.g70
            }
        }

        SoftPanel {
            id: calendar
            anchors.horizontalCenter: parent.horizontalCenter
            y: 226
            width: 340

            CalendarView {
                width: parent.width
            }
        }

        SystemPanel {
            id: system
            x: 96
            y: 64
            width: root.sideWidth
        }

        JournalPanel {
            id: journal
            anchors.right: parent.right
            anchors.rightMargin: 96
            y: 64
            width: root.sideWidth
        }
    }
}
