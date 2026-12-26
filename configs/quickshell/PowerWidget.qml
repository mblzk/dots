import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components
import "constellation.js" as Constellation
import "shapes.js" as Shapes

// The desktop's power button. Opening it draws a constellation upwards, one star per action,
// mildest nearest; what ends the session has to be held. One small surface throughout: it
// waits on the bottom layer and moves to the overlay layer while open, so the button
// itself can turn into something else, a different shape each time, and back.
PanelWindow {
    id: root

    readonly property var actions: [
        { name: "Lock", run: ["sh", "-c", "swaylock -C ~/.config/swaylock/swaylock.conf"] },
        { name: "Suspend", run: ["systemctl", "suspend"] },
        { name: "Log out", hold: true },
        { name: "Reboot", hold: true, run: ["systemctl", "reboot"] },
        { name: "Shut down", hold: true, run: ["systemctl", "poweroff"] }
    ]
    readonly property int holdTime: 800
    readonly property int buttonSize: 56
    // The button's edges line up with the observatory's side and top margins.
    readonly property real centreX: width - (screen.width >= 1500 ? 96 : 64) - buttonSize / 2
    readonly property real centreY: height - 64 - buttonSize / 2

    property bool open: false
    // 0 closed, 1 open; everything visible derives from it.
    property real progress: 0
    property string shape: "liftoff"
    // Seconds spent open; stops while closing, so moving shapes settle instead of racing back.
    property real time: 0
    readonly property bool raised: open || progress > 0
    property int selected: -1
    property int held: -1
    property real hold: 0

    signal tapped(int index)

    function toggle() {
        open = !open;
    }

    function run(index) {
        const action = actions[index];
        open = false;
        if (action.run)
            Quickshell.execDetached(action.run);
        else
            Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.exit()" : "exit");
    }

    function press(index) {
        if (!open || index < 0)
            return;
        selected = index;
        if (!actions[index].hold)
            return run(index);
        held = index;
        release.stop();
        fill.restart();
    }

    function letGo() {
        if (held < 0)
            return;
        if (hold < 0.5)
            tapped(held);
        held = -1;
        fill.stop();
        release.restart();
    }

    onOpenChanged: {
        // Reopening before it has closed carries on with the same shape.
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

    // Not Background: hyprpaper is there, and whichever starts last covers the other.
    WlrLayershell.layer: raised ? WlrLayer.Overlay : WlrLayer.Bottom
    WlrLayershell.namespace: "quickshell-power"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        bottom: true
        right: true
    }
    implicitWidth: 780
    implicitHeight: 720
    color: "transparent"
    mask: Region {
        item: root.open ? surface : button
    }

    // On demand: with exclusive focus the grab is cleared at once, and with none a focused
    // window keeps the keyboard.
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    HyprlandFocusGrab {
        windows: [root]
        active: root.open
        onCleared: root.open = false
    }

    NumberAnimation {
        id: morph
        target: root
        property: "progress"
    }
    // Liftoff rests once it is open; the other shapes keep moving.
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
        duration: root.holdTime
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

    Item {
        id: surface
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: root.open = false
        Keys.onUpPressed: root.selected = Math.min(root.actions.length - 1, root.selected + 1)
        Keys.onDownPressed: root.selected = Math.max(0, root.selected - 1)
        Keys.onReturnPressed: e => {
            if (!e.isAutoRepeat)
                root.press(root.selected);
        }
        Keys.onReleased: e => {
            if (e.key === Qt.Key_Return && !e.isAutoRepeat)
                root.letGo();
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.open
            onClicked: root.open = false
        }

        // Shade out of the screen's corner, so names stay readable over bright windows.
        // Painted once; only its opacity follows the menu.
        Canvas {
            anchors.fill: parent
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

            readonly property color accent: root.selected >= 0 && root.actions[root.selected].hold ? Theme.red : Theme.orange
            readonly property var state: ({
                    t: root.progress,
                    selected: root.selected,
                    hold: root.hold,
                    stem: root.shape === "liftoff",
                    ink: String(glyph.ink),
                    accent: String(accent),
                    star: String(Theme.alpha(Theme.gray, 0.85)),
                    line: String(Theme.alpha(Theme.gray, 0.32))
                })

            x: root.centreX - width / 2
            width: root.buttonSize
            height: root.centreY
            onStateChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.translate(width / 2, height);
                Constellation.draw(ctx, state);
            }
        }

        // The button itself, on its own small canvas because it repaints every frame.
        Canvas {
            id: glyph

            readonly property bool lively: root.raised || buttonMouse.containsMouse
            // Solid, with the whole canvas dimmed instead: shapes overlap their own strokes.
            property color ink: lively ? Theme.orange : Theme.gray
            readonly property var state: ({
                    t: root.progress,
                    time: root.time,
                    hold: root.hold,
                    ink: String(ink),
                    hot: String(root.shape === "liftoff" ? line.accent : root.hold > 0 ? Theme.red : Theme.orange)
                })

            x: root.centreX - width / 2
            y: root.centreY - height / 2
            width: 72
            height: 72
            opacity: lively ? 1 : 0.78
            onStateChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.translate(width / 2, height / 2);
                Shapes.draw(ctx, root.shape, state);
            }

            Behavior on ink {
                ColorAnimation {
                    duration: 200
                }
            }
            Behavior on opacity {
                NumberAnimation {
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
                readonly property real lit: Constellation.lit(root.progress, index)

                x: root.centreX + root.buttonSize / 2 - width
                y: root.centreY + Constellation.STARS[index][1] - height / 2
                width: 230
                height: 44
                enabled: root.open && lit === 1
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selected = index
                onExited: {
                    root.letGo();
                    if (root.selected === index)
                        root.selected = -1;
                }
                onPressed: root.press(index)
                onReleased: root.letGo()
                onCanceled: root.letGo()

                Label {
                    id: label
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.width - 64 - width + (1 - row.lit) * 10
                    opacity: row.lit
                    text: row.modelData.name
                    font.pixelSize: 17
                    color: root.selected === row.index ? line.accent : Theme.g90

                    transform: Translate {
                        id: shift
                    }
                }

                // A press let go too early shakes the name, as on HoldButton.
                SequentialAnimation {
                    id: nudge
                    NumberAnimation { target: shift; property: "x"; to: -3; duration: 80 }
                    NumberAnimation { target: shift; property: "x"; to: 3; duration: 120 }
                    NumberAnimation { target: shift; property: "x"; to: 0; duration: 80 }
                }
                Connections {
                    target: root
                    function onTapped(index) {
                        if (index === row.index)
                            nudge.restart();
                    }
                }
            }
        }

        MouseArea {
            id: buttonMouse
            x: root.centreX - width / 2
            y: root.centreY - height / 2
            width: root.buttonSize
            height: root.buttonSize
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggle()

            Item {
                id: button
                anchors.fill: parent
            }
        }
    }
}
