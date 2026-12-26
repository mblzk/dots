import QtQuick
import Quickshell
import qs

// Everything is placed as on a 1080 high screen and scaled by `unit`: cage has no scaling.
Item {
    id: root

    readonly property real unit: height / 1080
    readonly property int clockSize: 180
    // The stars still show the password that was sent.
    property bool sent: false
    property bool capsLock: false

    function send() {
        const password = field.text;
        if (password === "" && !Login.hasReader)
            return;
        sent = true;
        field.clear();
        Login.submit(password);
    }

    function clearSent() {
        sent = false;
        forget.stop();
        sky.reset();
    }

    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("wallpaper.jxl")
        sourceSize: Qt.size(width, height)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }

    Drift {
        id: sky
        anchors.fill: parent
        unit: root.unit
        mood: !root.sent ? "" : Login.waiting ? "checking" : Login.phase === "wrong" || (Login.phase === "finger" && Login.noticeBad) ? "wrong" : "checking"
        onMoodChanged: mood === "wrong" ? forget.restart() : forget.stop()
    }

    // Invisible, but a real text field: it handles AltGr and key repeat like any other.
    TextInput {
        id: field
        width: 1
        height: 1
        opacity: 0
        focus: true
        echoMode: TextInput.NoEcho
        onActiveFocusChanged: if (!activeFocus)
            forceActiveFocus()
        onTextChanged: {
            if (text === "" && root.sent)
                return;
            if (root.sent)
                root.clearSent();
            if (text !== "")
                Login.retry();
            sky.grow([...text].length);
        }

        Keys.onPressed: e => {
            // Wayland does not tell clients about Caps Lock, but letters give it away.
            if (e.key === Qt.Key_CapsLock)
                root.capsLock = !root.capsLock;
            else if (e.text.length === 1 && e.text.toLowerCase() !== e.text.toUpperCase())
                root.capsLock = (e.text === e.text.toUpperCase()) !== Boolean(e.modifiers & Qt.ShiftModifier);

            switch (e.key) {
            case Qt.Key_Return:
            case Qt.Key_Enter:
                if (!e.isAutoRepeat)
                    root.send();
                break;
            case Qt.Key_Escape:
                power.open = false;
                clear();
                break;
            // The stars only show the end of the password, so that is where editing happens.
            case Qt.Key_Left:
            case Qt.Key_Right:
            case Qt.Key_Home:
            case Qt.Key_Tab:
            case Qt.Key_Backtab:
                break;
            default:
                return;
            }
            e.accepted = true;
        }
    }

    // A refused password stays in red for a moment.
    Timer {
        id: forget
        interval: 1500
        onTriggered: root.clearSent()
    }

    component Line: Text {
        property real level: 0
        property real size: 28

        x: 100 * root.unit
        y: level * root.unit - baselineOffset
        font.family: Theme.font
        font.pixelSize: size * root.unit
        textFormat: Text.PlainText
    }

    Line {
        level: 964 - 0.7 * root.clockSize - 40
        width: root.width - 2 * x
        elide: Text.ElideRight
        text: Login.notice || (root.capsLock ? "Caps Lock is on" : Login.user)
        color: Login.notice ? (Login.noticeBad ? Theme.red : Theme.orange) : root.capsLock ? Theme.orange : Theme.g90
    }
    Line {
        x: (100 - 0.064 * root.clockSize) * root.unit
        level: 964
        size: root.clockSize
        font.weight: Font.ExtraLight
        font.letterSpacing: -0.04 * root.clockSize * root.unit
        text: Qt.formatTime(clock.date, "hh:mm")
        color: Theme.alpha(Theme.gray, 0.95)
    }
    Line {
        level: 1016
        text: clock.date.toLocaleDateString(Qt.locale("en_GB"), "dddd d MMMM")
        color: Theme.g70
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // Hides the pointer until it is used.
    MouseArea {
        property point seen: Qt.point(-1, -1)
        property bool used: false

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: used ? Qt.ArrowCursor : Qt.BlankCursor
        onPositionChanged: e => {
            if (seen.x >= 0 && (seen.x !== e.x || seen.y !== e.y))
                used = true;
            seen = Qt.point(e.x, e.y);
        }
        onClicked: power.open = false
    }

    PowerMenu {
        id: power
        anchors.fill: parent
        unit: root.unit
    }

    // Fades out before the session starts, so the gap until Hyprland appears is plain black.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: Login.phase === "ready" ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: 220
                onRunningChanged: if (!running && Login.phase === "ready")
                    Login.launch()
            }
        }
    }
}
