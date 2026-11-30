import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs
import qs.components

// The session's polkit agent: every pkexec / polkit prompt (ours and other apps') shows
// here, on the focused screen, with the keyboard grabbed until it is answered.
Scope {
    id: root

    readonly property var flow: agent.flow
    // Polkit names the account it wants (often root, not the user); show that, never $USER.
    readonly property string identity: {
        const i = flow?.selectedIdentity;
        return i ? (i.displayName || i.name || String(i)) : "administrator";
    }
    // The screen is chosen when a request starts and kept until it ends.
    property var pinnedScreen: null

    onFlowChanged: {
        password.text = "";
        pinnedScreen = flow ? (Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]) : null;
    }

    PolkitAgent {
        id: agent
    }

    PanelWindow {
        id: window

        screen: root.pinnedScreen ?? Quickshell.screens[0]
        visible: agent.isActive && root.flow !== null
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-polkit"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Ignore
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        color: Qt.rgba(2 / 255, 4 / 255, 8 / 255, 0.55)

        onVisibleChanged: {
            password.text = "";
            if (visible)
                password.forceActiveFocus();
        }

        // Escape cancels even while the field is disabled (PAM delay, fingerprint wait).
        contentItem.Keys.onEscapePressed: root.flow?.cancelAuthenticationRequest()

        function submit() {
            if (!root.flow)
                return;
            root.flow.submit(password.text);
            password.text = "";
        }

        Rectangle {
            anchors.centerIn: parent
            width: 420
            height: col.implicitHeight + 30
            color: Theme.panelBg
            border.width: 1
            border.color: Theme.g07

            Repeater {
                model: [[0, 0, 8, 1], [0, 0, 1, 8], [parent.width - 8, 0, 8, 1], [parent.width - 1, 0, 1, 8], [0, parent.height - 1, 8, 1], [0, parent.height - 8, 1, 8], [parent.width - 8, parent.height - 1, 8, 1], [parent.width - 1, parent.height - 8, 1, 8]]

                delegate: Rectangle {
                    required property var modelData
                    x: modelData[0]
                    y: modelData[1]
                    width: modelData[2]
                    height: modelData[3]
                    color: Theme.alpha(Theme.orange, 0.5)
                }
            }

            ColumnLayout {
                id: col
                x: 18
                y: 14
                width: parent.width - 36
                spacing: 10

                PanelHeader {
                    title: "AUTHENTICATION"
                    detail: "polkit"
                }

                Label {
                    Layout.fillWidth: true
                    text: root.flow?.message ?? ""
                    wrapMode: Text.Wrap
                    font.pixelSize: 14
                }
                Label {
                    Layout.fillWidth: true
                    visible: (root.flow?.actionId ?? "") !== ""
                    text: root.flow?.actionId ?? ""
                    color: Theme.g25
                    font.pixelSize: Theme.headerSize
                    elide: Text.ElideMiddle
                }

                RowLayout {
                    spacing: 10

                    Label {
                        icon: true
                        text: "\u{F0004}"
                        color: Theme.g45
                    }
                    Label {
                        text: root.identity
                        color: Theme.g90
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    color: "#02040a"
                    border.width: 1
                    border.color: password.activeFocus ? Theme.alpha(Theme.orange, 0.6) : Theme.g12

                    TextInput {
                        id: password
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 9
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.gray
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        echoMode: root.flow?.responseVisible ? TextInput.Normal : TextInput.Password
                        enabled: root.flow?.isResponseRequired ?? false
                        clip: true
                        onAccepted: window.submit()
                        Keys.onEscapePressed: root.flow?.cancelAuthenticationRequest()
                        onEnabledChanged: if (enabled)
                            forceActiveFocus()

                        Label {
                            visible: password.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: (root.flow?.inputPrompt ?? "").replace(/:\s*$/, "").toLowerCase() || "password"
                            color: Theme.g25
                        }
                    }
                }

                Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.flow?.supplementaryMessage ?? ""
                    color: root.flow?.supplementaryIsError ? Theme.red : Theme.g45
                    font.pixelSize: Theme.smallSize
                    wrapMode: Text.Wrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 6

                    Item {
                        Layout.fillWidth: true
                    }
                    FlatButton {
                        text: "CANCEL"
                        onClicked: root.flow?.cancelAuthenticationRequest()
                    }
                    FlatButton {
                        text: "AUTHENTICATE"
                        onClicked: window.submit()
                    }
                }
            }
        }
    }
}
