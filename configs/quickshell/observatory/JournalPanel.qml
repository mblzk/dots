import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

// At-a-glance journal. The three tiles double as filters (failed units, crashes, last
// upgrade); entries expand on click for the full text, mute and open-in-terminal.
SoftPanel {
    id: root

    property string view: "list"   // list | failed | crashes | upgrade
    property string open: ""
    property bool showMuted: false
    readonly property string scopeName: ({
            boot: "this boot",
            prev: "the previous boot",
            "7d": "7 days"
        })[Journal.scope]
    readonly property var unread: Journal.entries.filter(e => e.last > Journal.readAt)
    readonly property var visibleEntries: unread.filter(e => showMuted || !Journal.muted.includes(e.ident))
    readonly property int mutedCount: unread.filter(e => Journal.muted.includes(e.ident)).length

    function when(ms) {
        const d = new Date(ms), now = new Date();
        return d.toDateString() === now.toDateString() ? Qt.formatTime(d, "hh:mm") : d.toLocaleString(Qt.locale("en_GB"), "ddd hh:mm");
    }

    function ago(ms) {
        const days = Math.floor((Date.now() - ms) / 864e5);
        return days >= 1 ? days + "d ago" : Math.max(1, Math.floor((Date.now() - ms) / 36e5)) + "h ago";
    }

    function pick(v) {
        view = view === v ? "list" : v;
        open = "";
    }

    component Tile: ColumnLayout {
        id: tile

        property string name
        property string label
        property string value
        property color tone: Theme.g90

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: 5

        Label {
            text: tile.label
            font.pixelSize: Theme.labelSize
            font.letterSpacing: 1.8
            color: root.view === tile.name ? Theme.orange : tileMouse.containsMouse ? Theme.gray : Theme.g45
        }
        Label {
            text: tile.value
            font.pixelSize: 17
            color: tile.tone
        }
        Rectangle {
            implicitWidth: 24
            implicitHeight: 1
            color: root.view === tile.name ? Theme.orange : "transparent"
        }

        MouseArea {
            id: tileMouse
            Layout.fillWidth: true
            Layout.preferredHeight: 0
            hoverEnabled: true
        }
        TapHandler {
            onTapped: root.pick(tile.name)
        }
        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }
    }

    component Entry: ColumnLayout {
        id: entry

        required property var modelData
        readonly property bool expanded: root.open === modelData.key
        readonly property bool muted: Journal.muted.includes(modelData.ident)

        Layout.fillWidth: true
        spacing: 2

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: -4
            Layout.rightMargin: -4
            implicitHeight: body.implicitHeight + 14
            color: entry.expanded || hover.hovered ? Theme.g04 : "transparent"

            HoverHandler {
                id: hover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: root.open = entry.expanded ? "" : entry.modelData.key
            }

            ColumnLayout {
                id: body
                x: 4
                y: 7
                width: parent.width - 8
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 9

                    Label {
                        Layout.preferredWidth: Journal.scope === "boot" ? 42 : 78
                        text: root.when(entry.modelData.last)
                        color: Theme.g45
                    }
                    Rectangle {
                        implicitWidth: 7
                        implicitHeight: 7
                        color: entry.modelData.priority <= 3 ? Theme.red : "transparent"
                        border.width: 1
                        border.color: entry.modelData.priority <= 3 ? Theme.red : Theme.orange
                    }
                    Label {
                        Layout.fillWidth: true
                        text: entry.modelData.ident
                        color: Theme.g90
                        font.strikeout: entry.muted
                        elide: Text.ElideRight
                    }
                    Label {
                        visible: entry.modelData.count > 1
                        text: "×" + entry.modelData.count
                        color: Theme.g45
                    }
                }
                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: (Journal.scope === "boot" ? 42 : 78) + 25
                    text: entry.expanded ? entry.modelData.full : entry.modelData.message
                    color: entry.expanded ? Theme.g70 : Theme.g45
                    font.pixelSize: Theme.smallSize
                    font.strikeout: entry.muted && !entry.expanded
                    wrapMode: entry.expanded ? Text.WrapAnywhere : Text.NoWrap
                    elide: entry.expanded ? Text.ElideNone : Text.ElideRight
                    maximumLineCount: entry.expanded ? 8 : 1
                }
                RowLayout {
                    visible: entry.expanded
                    Layout.fillWidth: true
                    Layout.leftMargin: (Journal.scope === "boot" ? 42 : 78) + 25
                    Layout.topMargin: 6
                    spacing: 6

                    Label {
                        Layout.fillWidth: true
                        text: [entry.modelData.unit, entry.modelData.pid ? "pid " + entry.modelData.pid : ""].filter(s => s !== "").join(" · ")
                        color: Theme.g25
                        font.pixelSize: Theme.headerSize
                        elide: Text.ElideRight
                    }
                    FlatButton {
                        visible: !entry.modelData.crash
                        text: entry.muted ? "UNMUTE" : "MUTE"
                        onClicked: Journal.mute(entry.modelData.ident)
                    }
                    FlatButton {
                        text: entry.modelData.crash ? "COREDUMP ↗" : "OPEN ↗"
                        onClicked: Journal.openInTerminal(entry.modelData)
                    }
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
                text: "JOURNAL"
                color: Theme.orange
                font.pixelSize: Theme.headerSize
                font.letterSpacing: 2.4
            }
            Item {
                Layout.fillWidth: true
            }
            Tabs {
                options: ["boot", "prev", "7d"]
                current: Journal.scope
                onPicked: v => {
                    Journal.scope = v;
                    root.open = "";
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 8
            implicitHeight: 1
            color: Theme.g07
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 12
            spacing: 10

            Tile {
                name: "failed"
                label: "FAILED UNITS"
                value: Journal.failed.length
                tone: Journal.failed.length ? Theme.red : Theme.green
            }
            Tile {
                name: "crashes"
                label: "CRASHES"
                value: Journal.crashCount
                tone: Journal.crashCount ? Theme.red : Theme.green
            }
            Tile {
                visible: Journal.upgrade !== null
                name: "upgrade"
                label: "LAST UPGRADE"
                value: Journal.upgrade && Journal.upgrade.when > 0 ? root.ago(Journal.upgrade.when) : "—"
                tone: Journal.upgrade?.kernelPending || (Journal.upgrade?.restart.length ?? 0) > 0 ? Theme.orange : Theme.g90
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 8
            implicitHeight: 1
            color: Theme.g07
        }

        // Entries (and the crash filter, which is the same list narrowed to core dumps).
        Section {
            visible: root.view === "list" || root.view === "crashes"
            title: root.view === "crashes" ? "CORE DUMPS · " + root.scopeName.toUpperCase() : "ENTRIES"

            Tabs {
                visible: root.view === "list"
                options: ["err", "warn"]
                current: Journal.level
                onPicked: v => Journal.level = v
            }
        }
        Repeater {
            model: root.view === "crashes" ? Journal.crashes : root.view === "list" ? root.visibleEntries.slice(0, 8) : []

            delegate: Entry {}
        }
        Label {
            visible: root.view === "list" || root.view === "crashes"
            Layout.topMargin: 8
            text: root.view === "crashes" ? (Journal.crashes.length ? "" : "no crashes in " + root.scopeName) : root.visibleEntries.length > 8 ? (root.visibleEntries.length - 8) + " more in " + root.scopeName : root.visibleEntries.length ? "nothing older in " + root.scopeName : Journal.readAt > 0 && Journal.entries.length ? "all read · quiet since " + Qt.formatTime(new Date(Journal.readAt), "hh:mm") : "nothing in " + root.scopeName
            color: Theme.g25
            font.pixelSize: Theme.smallSize
        }

        // Failed units.
        Section {
            visible: root.view === "failed"
            title: "FAILED UNITS"
        }
        Repeater {
            model: root.view === "failed" ? Journal.failed : []

            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.topMargin: 6

                Label {
                    Layout.fillWidth: true
                    text: modelData.unit + (modelData.user ? "  (user)" : "")
                    color: Theme.g90
                    elide: Text.ElideRight
                }
                FlatButton {
                    text: "STATUS ↗"
                    onClicked: Caps.inTerminal(["systemctl"].concat(modelData.user ? ["--user"] : [], ["status", modelData.unit]))
                }
            }
        }
        Label {
            visible: root.view === "failed" && Journal.failed.length === 0
            Layout.topMargin: 8
            text: "no failed units"
            color: Theme.g25
            font.pixelSize: Theme.smallSize
        }

        // Last upgrade: what still runs old code, and whether the kernel needs a reboot.
        KeyValue {
            visible: root.view === "upgrade" && Journal.upgrade?.when > 0
            Layout.topMargin: 8
            key: Journal.upgrade?.when > 0 ? new Date(Journal.upgrade.when).toLocaleString(Qt.locale("en_GB"), "ddd d MMM · hh:mm") : ""
            value: (Journal.upgrade?.upgraded ?? 0) + " upgraded · " + (Journal.upgrade?.installed ?? 0) + " installed since"
        }
        Label {
            visible: root.view === "upgrade" && (Journal.upgrade?.kernelPending ?? false)
            Layout.topMargin: 6
            text: "running kernel " + (Journal.upgrade?.kernel ?? "") + " is no longer installed · reboot to load the new one"
            color: Theme.orange
            font.pixelSize: Theme.smallSize
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        Section {
            visible: root.view === "upgrade"
            title: "RUNNING OLD CODE"
        }
        Repeater {
            model: root.view === "upgrade" ? (Journal.upgrade?.restart ?? []) : []

            delegate: KeyValue {
                required property var modelData
                key: modelData.comm
                value: modelData.count > 1 ? "×" + modelData.count : ""
            }
        }
        Label {
            visible: root.view === "upgrade" && (Journal.upgrade?.restart.length ?? 0) === 0
            Layout.topMargin: 6
            text: "nothing · every process runs the installed version"
            color: Theme.g25
            font.pixelSize: Theme.smallSize
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 12
            spacing: 6

            FlatButton {
                visible: root.view === "list"
                text: "MARK ALL READ"
                onClicked: Journal.markRead()
            }
            Item {
                Layout.fillWidth: true
            }
            FlatButton {
                visible: root.view === "list" && root.mutedCount > 0
                text: (root.showMuted ? "HIDE " : "SHOW ") + root.mutedCount + " MUTED"
                onClicked: root.showMuted = !root.showMuted
            }
            FlatButton {
                text: "JOURNALCTL ↗"
                onClicked: Journal.openInTerminal(null)
            }
        }
    }
}
