import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// Notices in the upper right corner. Each has a star on its right whose ring empties as its time
// runs out, and a dashed route links the stars, starting at the bell. Pointing at a notice opens
// it in full and stops its clock.
PanelWindow {
    id: root

    // The bell.
    required property Item target
    readonly property bool active: Notices.screen === screen.name
    readonly property int cardWidth: 466
    readonly property int cardHeight: 74
    readonly property int gap: 10
    // Right of the text, for the star.
    readonly property int margin: 102
    // The stars' distance from the panel's left edge, by position in the stack.
    readonly property var starX: [429, 404, 423, 401, 427, 407]
    readonly property int ringRadius: 12
    // Clear of a star's ring, where the route stops.
    readonly property int clearance: 16
    property int typing: 0

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-notices"
    WlrLayershell.keyboardFocus: typing > 0 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        right: true
        bottom: true
    }
    implicitWidth: cardWidth + 50
    // The open list has them too, in the same place.
    visible: active && Notices.live.length > 0 && Popups.open !== "notices"
    color: "transparent"
    mask: Region {
        item: stack
    }

    // Asking for the keyboard after the click on Reply is too late for the compositor; a grab is
    // not. Clicking elsewhere ends it.
    HyprlandFocusGrab {
        windows: [root]
        active: root.typing > 0
        onCleared: root.typingStopped()
    }

    signal typingStopped

    function clamp(v) {
        return Math.max(0, Math.min(1, v));
    }
    function part(t, a, b) {
        return clamp((t - a) / (b - a));
    }
    function smooth(t) {
        return t * t * (3 - 2 * t);
    }
    function easeOut(t) {
        return 1 - Math.pow(1 - t, 3);
    }

    component Action: Label {
        id: action

        signal clicked

        font.pixelSize: 15
        color: mouse.containsMouse ? Theme.orange : Theme.g90

        Rectangle {
            y: parent.height + 1
            width: parent.width
            height: 1
            color: mouse.containsMouse ? Theme.orange : Theme.g25
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            anchors.margins: -5
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: action.clicked()
        }
    }

    component Star: Canvas {
        // Share of the ring that is left.
        property real remaining: 1
        property color accent: Theme.orange
        property color body: "#f6ecd8"
        property real size: 1
        readonly property var state: [remaining, String(accent), String(body), size]

        width: 34
        height: 34
        onStateChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d"), top = -Math.PI / 2;
            ctx.reset();
            ctx.translate(width / 2, height / 2);
            ctx.lineWidth = 1.4;
            ctx.strokeStyle = String(Theme.alpha(Theme.gray, 0.3));
            ctx.beginPath();
            ctx.arc(0, 0, root.ringRadius * size, 0, 2 * Math.PI, false);
            ctx.stroke();
            if (remaining > 0) {
                ctx.lineWidth = 2.3;
                ctx.strokeStyle = String(accent);
                ctx.beginPath();
                ctx.arc(0, 0, root.ringRadius * size, top, top + 2 * Math.PI * Math.min(remaining, 0.9999), false);
                ctx.stroke();
            }
            ctx.fillStyle = String(body);
            ctx.beginPath();
            ctx.arc(0, 0, 5.8 * size, 0, 2 * Math.PI, false);
            ctx.fill();
        }
    }

    // Dashes between two points, on a dark bed that keeps them readable over a white window.
    component Route: Item {
        id: route

        property point from
        property point to
        readonly property real length: Math.hypot(to.x - from.x, to.y - from.y)

        x: from.x
        y: from.y
        rotation: Math.atan2(to.y - from.y, to.x - from.x) * 180 / Math.PI
        transformOrigin: Item.TopLeft

        Rectangle {
            y: -3
            width: route.length
            height: 6
            color: Theme.alpha(Theme.panelBg, 0.85)
            antialiasing: true
        }
        Repeater {
            model: Math.ceil(route.length / 10.6)

            delegate: Rectangle {
                required property int index
                x: index * 10.6
                y: -0.7
                width: Math.min(6, route.length - x)
                height: 1.4
                color: Theme.alpha(Theme.gray, 0.62)
                antialiasing: true
            }
        }
    }

    Item {
        id: stack

        x: root.width - 10 - root.cardWidth
        y: Theme.barHeight + root.gap
        width: root.cardWidth
        height: column.height

        // mapToItem is not reactive; the bell only moves while nothing shows.
        readonly property point bell: root.visible ? Qt.point(root.target.mapToItem(null, root.target.width / 2, 0).x - (root.screen.width - root.width) - x, 26 - y) : Qt.point(0, 0)

        Column {
            id: column
            width: parent.width

            Repeater {
                id: cards
                model: ScriptModel {
                    values: root.active ? Notices.live : []
                }

                delegate: Item {
                    id: card

                    required property var modelData
                    required property int index
                    readonly property var notice: modelData

                    // 0 absent, 1 in place.
                    property real arrival: 0
                    readonly property real reach: root.easeOut(root.part(arrival, 0.2, 1))
                    readonly property color accent: notice.critical ? Theme.red : Theme.orange
                    property bool replying: false
                    readonly property bool open: !notice.closing && (hover.hovered || replying)
                    property real openness: open ? 1 : 0
                    // 1 on arrival, cooling to 0.
                    property real heat: 1

                    readonly property Item above: index > 0 && cards.count > 0 ? cards.itemAt(index - 1) : null
                    readonly property point node: Qt.point(panel.x + root.starX[notice.slot % root.starX.length], root.cardHeight / 2)
                    readonly property point from: above ? Qt.point(above.tip.x, above.y - y + above.tip.y) : Qt.point(stack.bell.x, stack.bell.y - y)
                    readonly property point tip: Qt.point(from.x + (node.x - from.x) * reach, from.y + (node.y - from.y) * reach)

                    width: root.cardWidth
                    height: (panel.height + root.gap) * root.smooth(root.part(arrival, 0, 0.55))

                    Behavior on openness {
                        NumberAnimation {
                            duration: 170
                            easing.type: Easing.InOutQuad
                        }
                    }

                    onReplyingChanged: root.typing += replying ? 1 : -1
                    Component.onDestruction: if (replying)
                        root.typing--
                    Component.onCompleted: arrive.start()

                    NumberAnimation {
                        id: arrive
                        target: card
                        property: "arrival"
                        to: 1
                        duration: 520
                    }
                    NumberAnimation {
                        id: leave
                        target: card
                        property: "arrival"
                        to: 0
                        duration: Notices.leaveTime - 20
                    }
                    SequentialAnimation {
                        id: cool
                        running: true
                        PropertyAction {
                            target: card
                            property: "heat"
                            value: 1
                        }
                        PauseAnimation {
                            duration: 500
                        }
                        NumberAnimation {
                            target: card
                            property: "heat"
                            to: 0
                            duration: 1400
                        }
                    }
                    Connections {
                        target: card.notice
                        function onRepeated() {
                            cool.restart();
                        }
                        function onClosingChanged() {
                            card.replying = false;
                            arrive.stop();
                            leave.stop();
                            if (card.notice.closing)
                                leave.start();
                            else
                                arrive.start();
                        }
                    }
                    Connections {
                        target: root
                        function onTypingStopped() {
                            card.replying = false;
                        }
                    }
                    Binding {
                        target: card.notice
                        property: "pointedAt"
                        value: hover.hovered || card.replying
                    }

                    Rectangle {
                        id: panel

                        x: (1 - root.easeOut(card.arrival)) * 40
                        width: root.cardWidth
                        height: root.cardHeight + (Math.max(root.cardHeight, body.implicitHeight + 2 * body.inset) - root.cardHeight) * card.openness
                        opacity: root.smooth(root.part(card.arrival, 0, 0.5))
                        color: Theme.panelBg
                        border.width: 1
                        border.color: card.notice.critical ? Theme.alpha(Theme.red, 0.75) : Qt.tint("#2b303c", Theme.alpha(Theme.orange, 0.9 * card.heat))
                        clip: true

                        HoverHandler {
                            id: hover
                            enabled: !card.notice.closing
                            cursorShape: Qt.PointingHandCursor
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: !card.notice.closing
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: e => e.button === Qt.RightButton ? Notices.dismiss(card.notice) : Notices.open(card.notice)
                        }

                        ColumnLayout {
                            id: body

                            readonly property int inset: second.visible || card.open ? 13 : 24

                            x: 23
                            y: inset
                            width: parent.width - x - root.margin
                            spacing: 0

                            Label {
                                Layout.fillWidth: true
                                Layout.rightMargin: thumb.visible ? thumb.width + 10 : 0
                                text: card.notice.summary || card.notice.app
                                color: card.notice.critical ? Theme.red : Theme.g90
                                font.pixelSize: 17
                                lineHeight: 24
                                lineHeightMode: Text.FixedHeight
                                elide: Text.ElideRight
                                wrapMode: card.open ? Text.Wrap : Text.NoWrap
                                maximumLineCount: card.open ? 3 : 1
                            }
                            RowLayout {
                                id: second
                                visible: card.notice.body !== "" || card.notice.count > 1
                                Layout.fillWidth: true
                                Layout.rightMargin: thumb.visible ? thumb.width + 10 : 0
                                spacing: 10

                                Label {
                                    visible: card.notice.count > 1
                                    Layout.alignment: Qt.AlignTop
                                    text: "×" + card.notice.count
                                    color: Theme.orange
                                    font.pixelSize: 15
                                    lineHeight: 22
                                    lineHeightMode: Text.FixedHeight
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: card.open ? card.notice.body : card.notice.body.replace(/\s+/g, " ")
                                    color: Theme.alpha(Theme.gray, 0.74)
                                    font.pixelSize: 15
                                    lineHeight: 22
                                    lineHeightMode: Text.FixedHeight
                                    elide: Text.ElideRight
                                    wrapMode: card.open ? Text.Wrap : Text.NoWrap
                                    maximumLineCount: card.open ? 9 : 1
                                }
                            }
                            Image {
                                visible: card.open && card.notice.picture !== "" && status === Image.Ready
                                Layout.topMargin: 8
                                Layout.preferredWidth: implicitHeight > 0 ? Math.min(240, 135 * implicitWidth / implicitHeight) : 0
                                Layout.preferredHeight: 135
                                source: card.notice.picture
                                sourceSize.height: 270
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                            }
                            Label {
                                visible: card.open && card.notice.app !== "" && card.notice.summary !== ""
                                Layout.topMargin: 5
                                text: card.notice.app
                                color: Theme.alpha(Theme.gray, 0.58)
                                font.pixelSize: 14
                            }
                            RowLayout {
                                visible: card.open && !card.replying && (card.notice.canReply || card.notice.actions.length > 0)
                                Layout.topMargin: 9
                                Layout.bottomMargin: 3
                                spacing: 20

                                Action {
                                    visible: card.notice.canReply
                                    text: "Reply"
                                    onClicked: {
                                        card.replying = true;
                                        answer.forceActiveFocus();
                                    }
                                }
                                Repeater {
                                    model: card.notice.actions

                                    delegate: Action {
                                        required property var modelData
                                        Layout.maximumWidth: 150
                                        elide: Text.ElideRight
                                        text: modelData.text
                                        onClicked: Notices.act(card.notice, modelData.id)
                                    }
                                }
                            }
                            RowLayout {
                                visible: card.replying
                                Layout.fillWidth: true
                                Layout.topMargin: 9
                                spacing: 14

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    color: Theme.g07
                                    clip: true

                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        width: parent.width
                                        height: 1
                                        color: Theme.orange
                                    }
                                    TextInput {
                                        id: answer
                                        anchors.fill: parent
                                        anchors.leftMargin: 9
                                        anchors.rightMargin: 9
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: Theme.g90
                                        selectionColor: Theme.alpha(Theme.orange, 0.4)
                                        font.family: Theme.font
                                        font.pixelSize: 15
                                        clip: true
                                        onAccepted: if (text.trim() !== "" && card.notice.canReply)
                                            Notices.reply(card.notice, text)
                                        Keys.onEscapePressed: {
                                            text = "";
                                            card.replying = false;
                                        }
                                    }
                                }
                                Action {
                                    visible: card.notice.canReply
                                    text: "Send"
                                    onClicked: answer.accepted()
                                }
                                Label {
                                    visible: !card.notice.canReply
                                    text: "Withdrawn"
                                    color: Theme.red
                                    font.pixelSize: 15
                                }
                            }
                        }

                        Image {
                            id: thumb
                            visible: !card.open && status === Image.Ready
                            x: parent.width - root.margin - width
                            y: 10
                            width: implicitHeight > 0 ? Math.max(40, Math.min(95, 54 * implicitWidth / implicitHeight)) : 0
                            height: 54
                            source: card.notice.picture
                            sourceSize.height: 108
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                    }

                    Route {
                        readonly property real full: Math.hypot(card.tip.x - card.from.x, card.tip.y - card.from.y)
                        readonly property real start: card.above ? root.clearance : 0

                        function along(d) {
                            return full > 0 ? Qt.point(card.from.x + (card.tip.x - card.from.x) * d / full, card.from.y + (card.tip.y - card.from.y) * d / full) : card.from;
                        }

                        visible: full > start + root.clearance * card.reach
                        from: along(start)
                        to: along(full - root.clearance * card.reach)
                    }

                    Star {
                        x: card.tip.x - width / 2
                        y: card.tip.y - height / 2
                        opacity: panel.opacity
                        size: card.reach
                        accent: card.accent
                        body: card.notice.critical ? "#ffb3ad" : "#f6ecd8"
                        remaining: card.notice.closing ? 0 : card.notice.value >= 0 ? card.notice.value / 100 : 1 - card.notice.spent
                    }
                }
            }
        }
    }
}
