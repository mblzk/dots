import QtQuick
import Quickshell
import qs
import "constellation.js" as Constellation
import "shapes.js" as Shapes

// The desktop's power button and its menu of stars, without the actions that need a session.
Item {
    id: root

    required property real unit
    readonly property var actions: [
        { name: "Suspend", run: ["systemctl", "suspend"] },
        { name: "Reboot", hold: true, run: ["systemctl", "reboot"] },
        { name: "Shut down", hold: true, run: ["systemctl", "poweroff"] }
    ]
    readonly property var stars: [[-7, -66], [-11, -134], [4, -178]]
    readonly property real centreX: width - 124 * unit
    readonly property real centreY: height - 92 * unit

    property bool open: false
    property real progress: 0
    property string shape: "liftoff"
    property real time: 0
    property int selected: -1
    property int held: -1
    property real hold: 0
    readonly property color accent: selected >= 0 && actions[selected].hold ? Theme.red : Theme.orange

    function run(index) {
        open = false;
        Quickshell.execDetached(actions[index].run);
    }

    function letGo() {
        if (held < 0)
            return;
        held = -1;
        fill.stop();
        release.restart();
    }

    onOpenChanged: {
        if (open && progress === 0) {
            const others = Shapes.names.filter(n => n !== shape);
            shape = others[Math.floor(Math.random() * others.length)];
            time = 0;
        }
        letGo();
        selected = -1;
        morph.stop();
        morph.to = open ? 1 : 0;
        morph.duration = open ? 620 * (1 - progress) : 420 * progress;
        morph.start();
    }

    NumberAnimation {
        id: morph
        target: root
        property: "progress"
    }
    FrameAnimation {
        running: root.open && root.shape !== "liftoff"
        onTriggered: root.time += frameTime
    }
    NumberAnimation {
        id: fill
        target: root
        property: "hold"
        from: 0
        to: 1
        duration: 800
        onFinished: {
            const index = root.held;
            root.held = -1;
            root.run(index);
            release.restart();
        }
    }
    NumberAnimation {
        id: release
        target: root
        property: "hold"
        to: 0
        duration: 180
    }

    // Shade out of the corner, so the names stay readable over the planet. Painted once.
    Canvas {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 780 * root.unit
        height: 720 * root.unit
        opacity: root.progress
        visible: opacity > 0
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.translate(width, height);
            ctx.scale(width / height, 1);
            const g = ctx.createRadialGradient(0, 0, 0, 0, 0, height);
            g.addColorStop(0, "rgba(2, 4, 9, 0.94)");
            g.addColorStop(0.62, "rgba(2, 4, 9, 0.84)");
            g.addColorStop(0.82, "rgba(2, 4, 9, 0.4)");
            g.addColorStop(1, "rgba(2, 4, 9, 0)");
            ctx.fillStyle = g;
            ctx.fillRect(-height, -height, height, height);
        }
    }

    Canvas {
        id: line

        readonly property var state: ({
                t: root.progress,
                selected: root.selected,
                hold: root.hold,
                stem: root.shape === "liftoff",
                ink: String(glyph.ink),
                accent: String(root.accent),
                star: String(Theme.alpha(Theme.gray, 0.85)),
                line: String(Theme.alpha(Theme.gray, 0.32)),
                stars: root.stars
            })

        visible: root.progress > 0
        x: root.centreX - width / 2
        y: root.centreY - height
        width: 56 * root.unit
        height: 220 * root.unit
        onStateChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.translate(width / 2, height);
            ctx.scale(root.unit, root.unit);
            Constellation.draw(ctx, state);
        }
    }

    Canvas {
        id: glyph

        readonly property bool lively: root.open || root.progress > 0 || button.containsMouse
        property color ink: lively ? Theme.orange : Theme.gray
        readonly property var state: ({
                t: root.progress,
                time: root.time,
                hold: root.hold,
                ink: String(ink),
                hot: String(root.shape === "liftoff" ? root.accent : root.hold > 0 ? Theme.red : Theme.orange)
            })

        x: root.centreX - width / 2
        y: root.centreY - height / 2
        width: 72 * root.unit
        height: width
        opacity: lively ? 1 : 0.78
        onStateChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.translate(width / 2, height / 2);
            ctx.scale(root.unit, root.unit);
            Shapes.draw(ctx, root.shape, state);
        }

        Behavior on ink {
            ColorAnimation {
                duration: 200
            }
        }
    }

    Repeater {
        model: root.actions

        delegate: MouseArea {
            id: row

            required property var modelData
            required property int index
            readonly property real lit: Constellation.lit(root.progress, index, root.stars)

            x: root.centreX + 28 * root.unit - width
            y: root.centreY + root.stars[index][1] * root.unit - height / 2
            width: 230 * root.unit
            height: 44 * root.unit
            enabled: root.open && lit === 1
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.selected = index
            onExited: {
                root.letGo();
                if (root.selected === index)
                    root.selected = -1;
            }
            onPressed: {
                if (!modelData.hold)
                    return root.run(index);
                root.held = index;
                release.stop();
                fill.restart();
            }
            onReleased: root.letGo()
            onCanceled: root.letGo()

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width - 64 * root.unit - width + (1 - row.lit) * 10 * root.unit
                opacity: row.lit
                text: row.modelData.name
                textFormat: Text.PlainText
                font.family: Theme.font
                font.pixelSize: 17 * root.unit
                color: root.selected === row.index ? root.accent : Theme.g90
            }
        }
    }

    MouseArea {
        id: button
        x: root.centreX - width / 2
        y: root.centreY - height / 2
        width: 56 * root.unit
        height: width
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.open = !root.open
    }
}
