import QtQuick
import QtQuick.Layouts
import qs

// Panel title row: orange small caps on the left, context on the right, hairline below.
ColumnLayout {
    id: root

    property string title
    property string detail

    Layout.fillWidth: true
    Layout.bottomMargin: 4
    spacing: 8

    RowLayout {
        Layout.fillWidth: true

        Label {
            text: root.title
            color: Theme.orange
            font.pixelSize: Theme.headerSize
            font.letterSpacing: 2.4
        }
        Item {
            Layout.fillWidth: true
        }
        Label {
            text: root.detail
            color: Theme.g45
            font.pixelSize: Theme.headerSize
            font.letterSpacing: 0.6
        }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.g07
    }
}
