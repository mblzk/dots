import QtQuick
import QtQuick.Layouts
import qs

// Section title with an optional right-hand slot (tabs, a hint value, a segmented control).
RowLayout {
    id: root

    property string title
    default property alias trailing: slot.data

    Layout.fillWidth: true
    Layout.topMargin: 10

    Label {
        text: root.title
        color: Theme.g45
        font.pixelSize: Theme.labelSize
        font.letterSpacing: 2
    }
    Item {
        Layout.fillWidth: true
    }
    RowLayout {
        id: slot
        spacing: 2
    }
}
