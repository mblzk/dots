import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.components
import qs.services

BarItem {
    clickable: true

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Label {
        Layout.alignment: Qt.AlignBaseline
        text: clock.date.toLocaleString(Qt.locale("en_GB"), "ddd dd.MM").toUpperCase()
        color: Theme.g70
    }
    Label {
        Layout.alignment: Qt.AlignBaseline
        text: Qt.formatDateTime(clock.date, "HH:mm")
        font.pixelSize: 16
        font.letterSpacing: 0.6
    }
    Label {
        Layout.alignment: Qt.AlignBaseline
        Layout.leftMargin: 2
        text: "MET"
        font.pixelSize: Theme.labelSize
        font.letterSpacing: 1.8
        color: Theme.g45
    }
    Label {
        Layout.alignment: Qt.AlignBaseline
        text: Uptime.text
        font.pixelSize: Theme.smallSize
        color: Theme.g25
    }
}
