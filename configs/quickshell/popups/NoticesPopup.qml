import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

// Notifications dunst has already closed, newest first. An entry expands for its full text,
// to show it again (which brings back its actions) or to remove it.
BarPopup {
    id: root

    property int expandedId: -1

    function when(ms) {
        const d = new Date(ms);
        return d.toDateString() === new Date().toDateString() ? Qt.formatTime(d, "hh:mm") : d.toLocaleString(Qt.locale("en_GB"), "ddd hh:mm");
    }

    onOpenChanged: expandedId = -1

    component Notice: Rectangle {
        id: notice

        required property var modelData
        readonly property bool expanded: root.expandedId === modelData.id

        width: ListView.view.width
        implicitHeight: body.implicitHeight + 16
        color: expanded || hover.hovered ? Theme.g04 : "transparent"

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: root.expandedId = notice.expanded ? -1 : notice.modelData.id
        }

        ColumnLayout {
            id: body
            x: 6
            y: 8
            width: parent.width - 12
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Label {
                    Layout.fillWidth: true
                    text: notice.modelData.app
                    color: notice.modelData.critical ? Theme.red : Theme.g45
                    font.pixelSize: Theme.smallSize
                    elide: Text.ElideRight
                }
                Label {
                    text: root.when(notice.modelData.time)
                    color: Theme.g45
                    font.pixelSize: Theme.smallSize
                }
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: notice.modelData.summary
                color: Theme.g90
                wrapMode: notice.expanded ? Text.Wrap : Text.NoWrap
                elide: notice.expanded ? Text.ElideNone : Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: notice.expanded ? notice.modelData.body : notice.modelData.body.replace(/\s+/g, " ")
                color: Theme.g70
                font.pixelSize: Theme.smallSize
                wrapMode: notice.expanded ? Text.Wrap : Text.NoWrap
                elide: Text.ElideRight
                maximumLineCount: notice.expanded ? 12 : 1
            }
            RowLayout {
                visible: notice.expanded
                Layout.topMargin: 6
                spacing: 6

                FlatButton {
                    text: "SHOW AGAIN"
                    // It appears where this list is.
                    onClicked: {
                        Dunst.showAgain(notice.modelData.id);
                        root.dismissed();
                    }
                }
                FlatButton {
                    text: "REMOVE"
                    onClicked: Dunst.remove(notice.modelData.id)
                }
            }
        }
    }

    ColumnLayout {
        width: parent.width
        spacing: 0

        RowLayout {
            Layout.fillWidth: true

            Label {
                text: "NOTICES"
                color: Theme.orange
                font.pixelSize: Theme.headerSize
                font.letterSpacing: 2.4
            }
            Item {
                Layout.fillWidth: true
            }
            Tabs {
                options: ["show", "pause"]
                current: Dunst.paused ? "pause" : "show"
                onPicked: v => {
                    if ((v === "pause") !== Dunst.paused)
                        Dunst.toggle();
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 8
            Layout.bottomMargin: 6
            implicitHeight: 1
            color: Theme.g07
        }

        Label {
            visible: Dunst.history.length === 0
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            text: "no notices"
            color: Theme.g45
        }
        ListView {
            id: list
            visible: count > 0
            Layout.fillWidth: true
            Layout.leftMargin: -6
            Layout.rightMargin: -6
            Layout.preferredHeight: Math.min(contentHeight, 520)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: Dunst.history
            delegate: Notice {}
        }

        RowLayout {
            visible: Dunst.history.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 10

            Item {
                Layout.fillWidth: true
            }
            FlatButton {
                text: "CLEAR"
                onClicked: Dunst.clear()
            }
        }
    }
}
