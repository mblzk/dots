import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.components

BarPopup {
    id: root

    property date shown: new Date()
    align: "center"
    panelWidth: 340

    function shift(months) {
        shown = new Date(shown.getFullYear(), shown.getMonth() + months, 1);
    }

    onVisibleChanged: if (visible)
        shown = new Date()

    ColumnLayout {
        width: parent.width
        spacing: 8

        WheelHandler {
            onWheel: e => root.shift(e.angleDelta.y > 0 ? -1 : 1)
        }

        RowLayout {
            Layout.fillWidth: true

            Label {
                text: "\u{F0141}"
                icon: true
                color: prev.containsMouse ? Theme.orange : Theme.gray

                MouseArea {
                    id: prev
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shift(-1)
                }
            }
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                font.bold: true
                text: Qt.locale().standaloneMonthName(root.shown.getMonth()) + " " + root.shown.getFullYear()
            }
            Label {
                text: "\u{F0142}"
                icon: true
                color: next.containsMouse ? Theme.orange : Theme.gray

                MouseArea {
                    id: next
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shift(1)
                }
            }
        }

        DayOfWeekRow {
            Layout.fillWidth: true
            locale: grid.locale

            delegate: Label {
                required property string shortName
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 11
                color: Theme.alpha(Theme.gray, 0.45)
                text: shortName
            }
        }

        MonthGrid {
            id: grid
            Layout.fillWidth: true
            month: root.shown.getMonth()
            year: root.shown.getFullYear()
            locale: Qt.locale("en_GB")

            delegate: Rectangle {
                required property var model
                implicitWidth: 34
                implicitHeight: 26
                radius: Theme.radius
                color: model.today ? Theme.alpha(Theme.orange, 0.15) : "transparent"

                Label {
                    anchors.centerIn: parent
                    font.pixelSize: 13
                    font.bold: parent.model.today
                    color: parent.model.today ? Theme.orange : Theme.gray
                    opacity: parent.model.month === grid.month ? 1 : 0.3
                    text: parent.model.day
                }
            }
        }
    }
}
