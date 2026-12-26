import QtQuick
import Quickshell
import qs

// The login screen, run by greetd as the user `greeter` inside cage. All of the logic is in
// Login.qml, which the login screens of styles share.
ShellRoot {
    settings.watchFiles: false

    Connections {
        target: Login
        function onPhaseChanged() {
            if (Login.phase === "ready")
                Login.launch();
        }
    }

    FloatingWindow {
        title: "Login"
        color: Theme.background
        implicitWidth: 1280
        implicitHeight: 720

        Column {
            anchors.centerIn: parent
            // cage has no scaling.
            scale: parent.height / 720
            width: 320
            spacing: 14

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Login.user
                font.pixelSize: 20
            }
            PasswordField {
                id: field
                width: parent.width
                focus: true
                Component.onCompleted: forceActiveFocus()
                onTextChanged: if (text !== "")
                    Login.retry()
                onAccepted: {
                    const password = text;
                    clear();
                    Login.submit(password);
                }
            }
            Label {
                width: parent.width
                height: 34
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                // Waiting: another password was sent before the last try was over.
                text: Login.waiting ? "Checking" : Login.notice || (Login.busy || Login.phase === "ready" ? "Checking" : "")
                color: Login.noticeBad && !Login.waiting ? Theme.alert : Theme.dim
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

                Button {
                    text: "Suspend"
                    onClicked: Quickshell.execDetached(["systemctl", "suspend"])
                }
                Button {
                    text: "Reboot"
                    confirm: true
                    onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                }
                Button {
                    text: "Shut down"
                    confirm: true
                    onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                }
            }
        }
    }
}
