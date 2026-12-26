pragma Singleton

import QtQuick
import Quickshell

// At most one bar popup is open at a time, on the screen it was opened from; "" means none.
Singleton {
    property string open: ""
    property string screen: ""

    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (!Quickshell.screens.some(s => s.name === screen))
                open = "";
        }
    }

    function toggle(name, screenName) {
        if (open === name && screen === screenName) {
            open = "";
        } else {
            open = name;
            screen = screenName;
        }
    }

    function dismiss(name) {
        if (open === name)
            open = "";
    }

    function isOpen(name, screenName) {
        return open === name && screen === screenName;
    }
}
