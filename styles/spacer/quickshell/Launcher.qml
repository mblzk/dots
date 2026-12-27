import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// The launcher: a flight path comes down from a planet's edge, leaning over as it goes, with a star
// for each match and the best one first. Right branches it to what else an application can do.
PanelWindow {
    id: root

    // Where things are in the panel, from its upper left corner.
    readonly property int startX: 42
    readonly property int startY: 72
    readonly property int first: 50
    readonly property int step: 45
    readonly property int actionStep: 36
    readonly property int nameGap: 26
    readonly property int bottomMargin: 30
    // How far right the path has leaned once it is `turn` deep.
    readonly property int lean: 150
    readonly property int turn: 352
    readonly property int moveTime: 130

    property bool open: false
    // 0 closed, 1 open.
    property real shown: open ? 1 : 0
    property var results: []
    property int selected: 0
    // The selected application's actions, while the path branches to them.
    property var branch: []
    property int action: 0

    readonly property var current: results[selected] ?? null
    readonly property int branchDepth: branch.length * actionStep
    readonly property int deepest: results.length > 0 ? depth(results.length - 1) + (selected === results.length - 1 ? branchDepth : 0) : 0
    // The path as drawn, following the above.
    property real end: deepest
    property real lit: results.length > 0 ? depth(selected) : 0
    property real fullTurn: turn + branchDepth

    function depth(index) {
        return first + index * step + (index > selected ? branchDepth : 0);
    }

    function pathX(depth) {
        return startX + lean * Math.pow(depth / fullTurn, 2);
    }

    function toggle() {
        if (open)
            return close();
        screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
        Hyprland.refreshToplevels();
        Popups.open = "";
        input.text = "";
        search();
        pointer.last = null;
        open = true;
        input.forceActiveFocus();
    }

    function close() {
        open = false;
    }

    function search() {
        branch = [];
        selected = 0;
        results = Apps.search(input.text);
    }

    function select(index) {
        branch = [];
        selected = index;
    }

    // Both lists go round.
    function move(by) {
        if (branch.length > 0)
            action = (action + by + branch.length) % branch.length;
        else if (results.length > 0)
            selected = (selected + by + results.length) % results.length;
    }

    function run(item) {
        if (!open || !item)
            return;
        close();
        Apps.run(item);
    }

    // The matching letters in white. Text outside them keeps the label's colour.
    function marked(name, hit) {
        const escape = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/ /g, "&nbsp;");
        let html = "", at = 0;
        for (const i of hit) {
            html += escape(name.slice(at, i)) + `<font color="#ffffff">${escape(name[i])}</font>`;
            at = i + 1;
        }
        return html + escape(name.slice(at));
    }

    // Loads the applications and their use now rather than at the first opening.
    Component.onCompleted: Apps.search("")

    visible: open || shown > 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-launcher"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    // The shade over the whole screen.
    color: Qt.rgba(2 / 255, 4 / 255, 8 / 255, 0.55 * shown)

    Behavior on shown {
        NumberAnimation {
            duration: root.open ? 140 : 110
            easing.type: Easing.OutCubic
        }
    }
    component Follow: NumberAnimation {
        duration: root.moveTime
        easing.type: Easing.OutCubic
    }
    // Set straight away while opening, so that nothing slides in from the last search.
    Behavior on end {
        enabled: root.shown === 1
        Follow {}
    }
    Behavior on lit {
        enabled: root.shown === 1
        Follow {}
    }
    Behavior on fullTurn {
        enabled: root.shown === 1
        Follow {}
    }

    component Star: Rectangle {
        property bool chosen: false
        property bool ringed: chosen

        width: chosen ? 9.6 : 6
        height: width
        radius: width / 2
        antialiasing: true
        color: chosen ? Theme.orange : "#d5d9e4"

        Rectangle {
            anchors.centerIn: parent
            visible: parent.ringed
            width: 20
            height: 20
            radius: 10
            antialiasing: true
            color: "transparent"
            border.width: 1.2
            border.color: Theme.alpha(Theme.orange, 0.65)
        }
    }

    // The path between two depths; the curve is a parabola, so one quadratic segment is exact.
    component Flight: ShapePath {
        id: flight

        property real from: 0
        property real to: 0

        fillColor: "transparent"
        startX: root.pathX(from)
        startY: root.startY + from

        PathQuad {
            x: root.pathX(flight.to)
            y: root.startY + flight.to
            controlX: root.startX + root.lean * flight.from * flight.to / Math.pow(root.fullTurn, 2)
            controlY: root.startY + (flight.from + flight.to) / 2
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    Rectangle {
        id: panel

        readonly property real longest: Math.max(0, ...root.results.map((r, i) => root.startX + root.lean * Math.pow(root.depth(i) / (root.turn + root.branchDepth), 2) + root.nameGap + letter.advanceWidth * r.name.length + 26))

        x: Math.round((root.width - 520) / 2)
        y: Math.round(root.height * 0.2)
        width: Math.min(760, Math.max(520, longest))
        height: root.startY + (root.deepest > 0 ? root.deepest + root.bottomMargin : 34)
        opacity: root.shown
        color: Theme.panelBg
        border.width: 1
        border.color: "#2b303c"
        clip: true

        Behavior on width {
            enabled: root.shown === 1
            Follow {}
        }
        Behavior on height {
            enabled: root.shown === 1
            Follow {}
        }

        TextMetrics {
            id: letter
            font.family: Theme.font
            font.pixelSize: 19
            text: "0"
        }

        MouseArea {
            anchors.fill: parent
        }
        // Which row the pointer is on counts only once it has moved: it may just happen to be there.
        QtObject {
            id: pointer
            property var last: null

            function moved(area, event) {
                const p = area.mapToItem(null, event.x, event.y), before = last;
                last = p;
                return before !== null && (before.x !== p.x || before.y !== p.y);
            }
        }

        // The planet's edge, with its glow.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            component Limb: ShapePath {
                fillColor: "transparent"

                PathAngleArc {
                    centerX: 192
                    centerY: 80 - 1400
                    radiusX: 1400
                    radiusY: 1400
                    startAngle: 60
                    sweepAngle: 40
                }
            }
            Limb {
                strokeWidth: 22
                strokeColor: Theme.alpha(Theme.orange, 0.035)
            }
            Limb {
                strokeWidth: 13
                strokeColor: Theme.alpha(Theme.orange, 0.06)
            }
            Limb {
                strokeWidth: 6
                strokeColor: Theme.alpha(Theme.orange, 0.12)
            }
            Limb {
                strokeWidth: 1.6
                strokeColor: Theme.alpha(Theme.orange, 0.85)
            }
        }

        TextInput {
            id: input
            x: root.startX + root.nameGap
            y: 18
            width: parent.width - x - 60
            height: 34
            clip: true
            color: "#ffffff"
            font.family: Theme.font
            font.pixelSize: 21
            verticalAlignment: TextInput.AlignVCenter
            selectionColor: Theme.alpha(Theme.orange, 0.4)
            cursorDelegate: Rectangle {
                width: 2
                color: Theme.orange
            }
            onTextEdited: root.search()

            Keys.onPressed: e => {
                e.accepted = true;
                switch (e.key) {
                case Qt.Key_Escape:
                    return root.close();
                case Qt.Key_Down:
                case Qt.Key_Tab:
                    return root.move(1);
                case Qt.Key_Up:
                case Qt.Key_Backtab:
                    return root.move(-1);
                case Qt.Key_Return:
                case Qt.Key_Enter:
                    return e.isAutoRepeat ? undefined : root.run(root.branch[root.action] ?? root.current);
                case Qt.Key_Right:
                    // Within the text it moves the cursor, as usual.
                    if (root.branch.length > 0)
                        return;
                    if (cursorPosition === text.length && e.modifiers === Qt.NoModifier) {
                        root.action = 0;
                        root.branch = Apps.actions(root.current);
                        return;
                    }
                    break;
                case Qt.Key_Left:
                    if (root.branch.length > 0) {
                        root.branch = [];
                        return;
                    }
                }
                e.accepted = false;
            }
        }

        Shape {
            anchors.fill: parent
            visible: root.results.length > 0
            preferredRendererType: Shape.CurveRenderer

            Flight {
                from: 12
                to: Math.max(12, root.end * (0.35 + 0.65 * root.shown))
                strokeWidth: 1.1
                strokeColor: Theme.alpha(Theme.gray, 0.32)
            }
            Flight {
                from: root.end + 6
                to: root.end + 26
                strokeWidth: 1.1
                strokeColor: Theme.alpha(Theme.gray, 0.4)
                strokeStyle: ShapePath.DashLine
                dashPattern: [2, 5]
            }
            Flight {
                from: 12
                to: Math.max(12, Math.min(root.lit, root.end) * (0.35 + 0.65 * root.shown))
                strokeWidth: 1.8
                strokeColor: Theme.alpha(Theme.orange, 0.75)
            }
        }

        Star {
            x: root.startX - width / 2
            y: root.startY - height / 2
            width: 7.2
            color: Theme.orange
            ringed: true
        }

        Repeater {
            model: ScriptModel {
                values: root.results.map(r => r.key)
            }

            delegate: Item {
                id: row

                required property string modelData
                required property int index
                readonly property var item: root.results.find(r => r.key === modelData) ?? null
                readonly property bool chosen: index === root.selected
                property real depth: root.depth(index)

                x: root.pathX(depth)
                y: root.startY + depth
                width: panel.width - x
                opacity: 0
                Component.onCompleted: opacity = 1

                Behavior on depth {
                    enabled: root.shown === 1
                    Follow {}
                }
                Behavior on opacity {
                    Follow {}
                }

                Star {
                    x: -width / 2
                    y: -height / 2
                    chosen: row.chosen
                    ringed: chosen && root.branch.length === 0
                }
                Label {
                    x: root.nameGap
                    y: -height / 2
                    width: parent.width - x - 14
                    textFormat: Text.StyledText
                    text: row.item ? root.marked(row.item.name, row.chosen ? [] : row.item.hit) : ""
                    color: row.chosen ? Theme.orange : Theme.alpha(Theme.gray, 0.74)
                    font.pixelSize: 19
                    elide: Text.ElideRight
                }
                MouseArea {
                    x: -20
                    y: -root.step / 2
                    width: parent.width + 20
                    height: root.step
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: e => {
                        if (pointer.moved(this, e) && !(row.chosen && root.branch.length > 0))
                            root.select(row.index);
                    }
                    onClicked: root.run(row.item)
                }
            }
        }

        // The branch.
        Repeater {
            model: root.branch

            delegate: Item {
                id: side

                required property var modelData
                required property int index
                readonly property bool chosen: index === root.action
                readonly property real depth: at(index)
                readonly property point from: index === 0 ? Qt.point(root.pathX(root.depth(root.selected)), root.depth(root.selected)) : Qt.point(root.pathX(at(index - 1)) + 40, at(index - 1))

                function at(i) {
                    return root.depth(root.selected) + (i + 1) * root.actionStep + 3;
                }

                x: root.pathX(depth) + 40
                y: root.startY + depth
                width: panel.width - x
                opacity: 0
                Component.onCompleted: opacity = 1

                Behavior on opacity {
                    Follow {}
                }

                // From the star before, clear of both.
                Rectangle {
                    readonly property real dx: side.x - side.from.x
                    readonly property real dy: side.depth - side.from.y
                    readonly property real gap: side.index === 0 ? 10 : 7

                    x: -dx + dx / Math.hypot(dx, dy) * gap
                    y: -dy + dy / Math.hypot(dx, dy) * gap
                    width: Math.hypot(dx, dy) - gap - (side.chosen ? 12 : 7)
                    height: 1.3
                    transformOrigin: Item.TopLeft
                    rotation: Math.atan2(dy, dx) * 180 / Math.PI
                    antialiasing: true
                    color: Theme.alpha(Theme.gray, side.index <= root.action ? 0.75 : 0.25)
                }
                Star {
                    x: -width / 2
                    y: -height / 2
                    chosen: side.chosen
                }
                Label {
                    x: 22
                    y: -height / 2
                    width: parent.width - x - 14
                    text: side.modelData.name
                    color: side.chosen ? Theme.orange : Theme.alpha(Theme.gray, 0.74)
                    font.pixelSize: 19
                    elide: Text.ElideRight
                }
                MouseArea {
                    x: -20
                    y: -root.actionStep / 2
                    width: parent.width + 20
                    height: root.actionStep
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: e => {
                        if (pointer.moved(this, e))
                            root.action = side.index;
                    }
                    onClicked: root.run(side.modelData)
                }
            }
        }
    }
}
