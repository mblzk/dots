import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs

// The session's polkit agent: every request for an administrator's password shows here.
Scope {
    id: root

    readonly property var flow: agent.flow
    // Polkit names the account it wants, often root and not the user.
    readonly property string account: {
        const i = flow?.selectedIdentity;
        return i ? i.displayName || i.name || String(i) : "administrator";
    }
    // Chosen when a request starts and kept until it ends.
    property var screen: null

    onFlowChanged: {
        field.clear();
        screen = flow ? Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null : null;
    }

    function submit() {
        flow?.submit(field.text);
        field.clear();
    }

    PolkitAgent {
        id: agent
    }

    PanelWindow {
        screen: root.screen ?? Quickshell.screens[0] ?? null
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
        color: "#99000000"
        // Also while the field is disabled, waiting for PAM or a fingerprint.
        contentItem.Keys.onEscapePressed: root.flow?.cancelAuthenticationRequest()
        onVisibleChanged: {
            field.clear();
            if (visible)
                field.forceActiveFocus();
        }

        Rectangle {
            anchors.centerIn: parent
            width: 420
            height: content.implicitHeight + 40
            color: Theme.background
            border.width: 1
            border.color: Theme.raised

            Column {
                id: content
                x: 20
                y: 20
                width: parent.width - 40
                spacing: 12

                // First and of fixed height: the message is up to whoever asks.
                Label {
                    width: parent.width
                    text: `Password of ${root.account}`
                    color: Theme.accent
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: root.flow?.message ?? ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 6
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: root.flow?.actionId ?? ""
                    color: Theme.dim
                    font.pixelSize: Theme.smallSize
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                PasswordField {
                    id: field
                    width: parent.width
                    prompt: (root.flow?.inputPrompt ?? "").replace(/:\s*$/, "") || "Password"
                    echoMode: root.flow?.responseVisible ? TextInput.Normal : TextInput.Password
                    enabled: root.flow?.isResponseRequired ?? false
                    onEnabledChanged: if (enabled)
                        forceActiveFocus()
                    onAccepted: root.submit()
                }
                Label {
                    width: parent.width
                    visible: text !== ""
                    text: root.flow?.supplementaryMessage ?? ""
                    color: root.flow?.supplementaryIsError ? Theme.alert : Theme.dim
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                }
                Row {
                    spacing: 8

                    Button {
                        text: "OK"
                        onClicked: root.submit()
                    }
                    Button {
                        text: "Cancel"
                        onClicked: root.flow?.cancelAuthenticationRequest()
                    }
                }
            }
        }
    }
}
