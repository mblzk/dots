pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// Volume or brightness just after a key changed it, for the bar to show in place of the day line.
Singleton {
    id: root

    property string name
    property int percent
    property string screen
    readonly property alias shown: timer.running

    function show(what, value) {
        name = what;
        percent = Math.max(0, Math.min(100, value));
        screen = Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
        timer.restart();
    }

    Timer {
        id: timer
        interval: 1500
    }
}
