// Month grid with ISO week numbers and today's daylight; shared by the dropdown and the observatory.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services

Item {
    id: root

    property int offset: 0
    readonly property date today: clock.date
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + offset, 1)
    readonly property real weekCol: 34
    readonly property real dayCol: (width - weekCol) / 7
    readonly property var rows: {
        const start = new Date(shown);
        start.setDate(1 - (shown.getDay() + 6) % 7);
        // ISO weeks belong to the year of their Thursday (e.g. 2027-01-01 is week 53 of 2026).
        const thursdayYear = d => new Date(d.getFullYear(), d.getMonth(), d.getDate() + 3 - (d.getDay() + 6) % 7).getFullYear();
        const todayKey = today.toDateString(), thisWeek = isoWeek(today) + "/" + thursdayYear(today);
        return Array.from({
            length: 6
        }, (_, r) => {
            const first = new Date(start.getFullYear(), start.getMonth(), start.getDate() + r * 7);
            return {
                week: isoWeek(first),
                current: isoWeek(first) + "/" + thursdayYear(first) === thisWeek,
                days: Array.from({
                    length: 7
                }, (_, c) => {
                    const d = new Date(first.getFullYear(), first.getMonth(), first.getDate() + c);
                    return {
                        day: d.getDate(),
                        other: d.getMonth() !== shown.getMonth(),
                        today: d.toDateString() === todayKey,
                        past: d < today && d.toDateString() !== todayKey
                    };
                })
            };
        });
    }

    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        t.setUTCDate(t.getUTCDate() + 4 - (t.getUTCDay() || 7));
        return Math.ceil(((t - Date.UTC(t.getUTCFullYear(), 0, 1)) / 864e5 + 1) / 7);
    }

    function dur(m) {
        m = Math.round(m);
        return Math.floor(m / 60) + "h " + String(m % 60).padStart(2, "0") + "m";
    }

    implicitWidth: 304
    implicitHeight: col.implicitHeight

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    component NavButton: Rectangle {
        id: nb

        property string text
        signal clicked

        implicitWidth: Math.max(24, label.implicitWidth + 12)
        implicitHeight: 24
        color: "transparent"
        border.width: 1
        border.color: mouse.containsMouse ? Theme.alpha(Theme.orange, 0.3) : Theme.g12

        Label {
            id: label
            anchors.centerIn: parent
            text: nb.text
            font.pixelSize: nb.text.length > 1 ? Theme.labelSize : Theme.fontSize
            font.letterSpacing: nb.text.length > 1 ? 1.6 : 0
            color: mouse.containsMouse ? Theme.orange : Theme.g45
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: nb.clicked()
        }
    }

    ColumnLayout {
        id: col
        width: parent.width
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 12

            Label {
                Layout.alignment: Qt.AlignBaseline
                text: root.shown.toLocaleString(Qt.locale("en_GB"), "MMMM")
                font.pixelSize: 17
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                Layout.leftMargin: 6
                text: root.shown.getFullYear()
                color: Theme.g45
                font.pixelSize: 14
            }
            Item {
                Layout.fillWidth: true
            }
            NavButton {
                visible: root.offset !== 0
                text: "TODAY"
                onClicked: root.offset = 0
            }
            NavButton {
                text: "‹"
                onClicked: root.offset--
            }
            NavButton {
                text: "›"
                onClicked: root.offset++
            }
        }

        // Weekday header.
        Row {
            Item {
                width: root.weekCol
                height: 22
            }
            Repeater {
                model: ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]

                delegate: Rectangle {
                    required property string modelData
                    required property int index
                    width: root.dayCol
                    height: 22
                    color: index > 4 ? Theme.alpha(Theme.gray, 0.025) : "transparent"

                    Label {
                        anchors.centerIn: parent
                        text: parent.modelData
                        font.pixelSize: Theme.labelSize
                        font.letterSpacing: 1.2
                        color: Theme.g45
                    }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            implicitHeight: 1
            color: Theme.g07
        }

        Repeater {
            model: root.rows

            delegate: Row {
                id: week

                required property var modelData

                Rectangle {
                    width: root.weekCol
                    height: 25
                    color: week.modelData.current ? Theme.alpha(Theme.orange, 0.045) : "transparent"

                    Label {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: week.modelData.week
                        font.pixelSize: Theme.labelSize
                        color: week.modelData.current ? Theme.alpha(Theme.orange, 0.6) : Theme.g25
                    }
                    Rectangle {
                        anchors.right: parent.right
                        width: 1
                        height: parent.height
                        color: Theme.g07
                    }
                }

                Repeater {
                    model: week.modelData.days

                    delegate: Rectangle {
                        id: cell

                        required property var modelData
                        required property int index

                        width: root.dayCol
                        height: 25
                        color: week.modelData.current ? Theme.alpha(Theme.orange, 0.045) : index > 4 ? Theme.alpha(Theme.gray, 0.025) : "transparent"

                        Label {
                            anchors.centerIn: parent
                            text: cell.modelData.day
                            color: cell.modelData.other ? Theme.alpha(Theme.gray, 0.13) : cell.modelData.today ? Theme.orange : cell.modelData.past ? Theme.g45 : Theme.g90
                        }
                        Rectangle {
                            visible: cell.modelData.today && !cell.modelData.other
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            width: 14
                            height: 2
                            color: Theme.orange
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: Sun.valid || Sun.polar !== ""
            Layout.fillWidth: true
            Layout.topMargin: 12
            implicitHeight: 1
            color: Theme.g07
        }
        RowLayout {
            visible: Sun.valid || Sun.polar !== ""
            Layout.fillWidth: true
            Layout.topMargin: 12
            spacing: 10

            Rectangle {
                implicitWidth: 8
                implicitHeight: 8
                radius: 4
                color: Theme.orange
            }
            Label {
                text: Sun.polar === "day" ? "sun up all day" : Sun.polar === "night" ? "no sunrise today" : "↑ " + Qt.formatTime(Sun.sunrise, "hh:mm") + "   ↓ " + Qt.formatTime(Sun.sunset, "hh:mm")
                color: Theme.g70
            }
            Item {
                Layout.fillWidth: true
            }
            Label {
                visible: Sun.valid
                text: root.dur(Sun.dayLength)
                color: Theme.g90
            }
            Label {
                visible: Sun.valid
                text: (Sun.dayDelta >= 0 ? "+" : "−") + Math.abs(Sun.dayDelta).toFixed(0) + "m"
                color: Theme.g45
            }
        }
    }

    WheelHandler {
        target: null
        onWheel: e => root.offset += e.angleDelta.y > 0 ? -1 : 1
    }
}
