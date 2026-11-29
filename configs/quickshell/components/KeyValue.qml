import QtQuick
import QtQuick.Layouts
import qs

RowLayout {
    id: root

    property string key
    property string value
    property color valueColor: Theme.g90

    Layout.fillWidth: true

    Label {
        text: root.key
        color: Theme.g45
    }
    Item {
        Layout.fillWidth: true
    }
    Label {
        text: root.value
        color: root.valueColor
    }
}
