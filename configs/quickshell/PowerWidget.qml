import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components

PanelWindow {
    id: root

    property bool armed: false
    // The options grid replaces the icon in place, so the second click of a double-click
    // would otherwise land on whatever action sits under the pointer.
    property bool settled: false

    onArmedChanged: {
        settled = false;
        if (armed)
            settle.restart();
    }

    function run(action) {
        armed = false;
        if (action === "logout")
            Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.exit()" : "exit");
        else
            Quickshell.execDetached({
                lock: ["sh", "-c", "swaylock -C ~/.config/swaylock/swaylock.conf"],
                suspend: ["systemctl", "suspend"],
                reboot: ["systemctl", "reboot"],
                shutdown: ["systemctl", "poweroff"]
            }[action]);
    }

    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "quickshell-power"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        bottom: true
        right: true
    }
    margins {
        right: Math.round(screen.width * 0.05)
        bottom: Math.round(screen.height * 0.10)
    }
    implicitWidth: 120
    implicitHeight: 120
    color: "transparent"

    Timer {
        interval: 5000
        running: root.armed && !options.containsMouse
        onTriggered: root.armed = false
    }

    Timer {
        id: settle
        interval: 400
        onTriggered: root.settled = true
    }

    Rectangle {
        anchors.fill: parent
        visible: !root.armed
        radius: 6
        color: power.containsMouse ? Theme.alpha(Theme.gray, 0.1) : Theme.alpha(Theme.black, 0.2)
        border.width: 1
        border.color: power.containsMouse ? Theme.alpha(Theme.orange, 0.4) : Theme.alpha(Theme.gray, 0.1)

        Behavior on color {
            ColorAnimation {
                duration: 500
            }
        }

        Label {
            anchors.centerIn: parent
            font.pixelSize: 80
            color: power.containsMouse ? Theme.alpha(Theme.orange, 0.4) : Theme.alpha(Theme.gray, 0.2)
            text: "\u{F0425}"
        }

        MouseArea {
            id: power
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.armed = true
        }
    }

    MouseArea {
        id: options
        anchors.fill: parent
        visible: root.armed
        hoverEnabled: true

        GridLayout {
            anchors.fill: parent
            columns: 3
            rowSpacing: 0
            columnSpacing: 0

            Repeater {
                model: [
                    { action: "lock", glyph: "\u{F033E}", tip: "Lock" },
                    { action: "suspend", glyph: "\u{F0904}", tip: "Suspend" },
                    { action: "logout", glyph: "\u{F0343}", tip: "Log out" },
                    { action: "reboot", glyph: "\u{F0709}", tip: "Reboot" },
                    { action: "shutdown", glyph: "\u{23FC}", tip: "Shut down" },
                    { action: "cancel", glyph: "\u{EAB5}", tip: "Cancel" }
                ]

                delegate: Rectangle {
                    id: opt

                    required property var modelData
                    readonly property bool danger: modelData.action === "shutdown" || modelData.action === "reboot"

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: optMouse.containsMouse ? Theme.black : Theme.alpha(Theme.black, 0.9)

                    Label {
                        anchors.centerIn: parent
                        font.pixelSize: 26
                        color: !optMouse.containsMouse ? Theme.alpha(Theme.gray, 0.7) : opt.danger ? Theme.alpha(Theme.red, 0.8) : Theme.alpha(Theme.orange, 0.8)
                        text: opt.modelData.glyph
                    }

                    MouseArea {
                        id: optMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.settled)
                                return;
                            if (opt.modelData.action === "cancel")
                                root.armed = false;
                            else
                                root.run(opt.modelData.action);
                        }
                    }

                    Tooltip {
                        target: opt
                        text: opt.modelData.tip
                        shown: optMouse.containsMouse
                    }
                }
            }
        }
    }
}
