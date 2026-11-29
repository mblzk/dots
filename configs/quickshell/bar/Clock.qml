import QtQuick
import Quickshell
import qs.components

BarItem {
    id: root

    signal toggleCalendar

    minWidth: 220
    clickable: true
    onClicked: root.toggleCalendar()

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Label {
        text: Qt.formatDateTime(clock.date, "dd/MM/yy  HH:mm")
    }
}
