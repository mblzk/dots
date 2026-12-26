import QtQuick
import Quickshell
import qs

// The login screen, run by greetd as the user `greeter` inside cage.
ShellRoot {
    settings.watchFiles: false

    FloatingWindow {
        title: "Login"
        color: "#04060c"
        implicitWidth: 1280
        implicitHeight: 720

        Greeter {
            anchors.fill: parent
        }
    }
}
