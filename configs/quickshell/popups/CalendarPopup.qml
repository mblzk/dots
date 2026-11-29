import QtQuick
import qs
import qs.components

BarPopup {
    id: root

    align: "center"
    panelWidth: 340
    onVisibleChanged: if (visible)
        view.offset = 0

    CalendarView {
        id: view
        width: parent.width
    }
}
