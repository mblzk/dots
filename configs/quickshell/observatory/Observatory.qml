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
    // Below ~1500 px the calendar leaves the observatory (it's one click away in the bar), so
    // the side panels keep a usable width and a gap to the clock.
    readonly property bool wide: width >= 1500
    readonly property real margin: wide ? 96 : 64
    readonly property real sideWidth: Math.min(480, (width - 2 * margin - 2 * 40 - (wide ? 340 : 300)) / 2)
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
            item: root.wide ? calendar : null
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
            id: head
            anchors.horizontalCenter: parent.horizontalCenter
            y: system.y

            // Only as tall as the digits, so their tops line up with the side panels and the
            // gaps below are real ones, without the font's own line spacing.
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: time.width
                height: digits.tightBoundingRect.height

                TextMetrics {
                    id: digits
                    font: time.font
                    text: "0"
                }
                Label {
                    id: time
                    y: -baselineOffset - digits.tightBoundingRect.y
                    text: Qt.formatTime(clock.date, "HH:mm")
                    font.pixelSize: 112
                    font.weight: Font.ExtraLight
                    font.letterSpacing: -3
                    color: Theme.alpha(Theme.gray, 0.92)
                }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: 28
                text: clock.date.toLocaleString(Qt.locale("en_GB"), "dddd · d MMMM").toUpperCase()
                font.pixelSize: 13
                font.letterSpacing: 5.5
                color: Theme.g70
            }
            Item {
                width: 1
                height: 16
                visible: arc.visible
            }
            SunArc {
                id: arc
                visible: Sun.valid || Sun.polar !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(480, root.width - 2 * (root.margin + root.sideWidth + 40))
            }
        }

        SoftPanel {
            id: calendar
            visible: root.wide
            anchors.horizontalCenter: parent.horizontalCenter
            y: head.y + head.height + 44
            width: 340

            CalendarView {
                sunRow: !arc.visible
                width: parent.width
            }
        }

        SystemPanel {
            id: system
            x: root.margin
            y: 64
            width: root.sideWidth
        }

        JournalPanel {
            id: journal
            anchors.right: parent.right
            anchors.rightMargin: root.margin
            y: 64
            width: root.sideWidth
            // On short screens, stop above the power button in the corner below.
            maxRows: Math.max(1, Math.min(8, Math.floor((root.height - 416) / 49)))
        }
    }
}
