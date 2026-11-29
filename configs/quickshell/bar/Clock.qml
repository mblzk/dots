import QtQuick
import Quickshell
import qs
import qs.components

BarItem {
    minWidth: 220
    clickable: true
    onClicked: Popups.toggle("calendar")

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Label {
        text: Qt.formatDateTime(clock.date, "dd/MM/yy  HH:mm")
    }
}
