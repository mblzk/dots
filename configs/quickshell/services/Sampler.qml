pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower

// The one sampling clock every /proc reader follows: 2 s on AC, 5 s on battery.
// `longTick` drives the 15-minute histories.
Singleton {
    id: root

    readonly property int interval: UPower.onBattery ? 5000 : 2000
    readonly property int longInterval: 10000
    readonly property int shortLength: 90
    readonly property int longLength: 90

    signal tick
    signal longTick

    // Elapsed tick time rather than wall-clock time, so a clock step can't stall longTick.
    property int _elapsed: 0

    Timer {
        interval: root.interval
        running: true
        repeat: true
        onTriggered: {
            root.tick();
            root._elapsed += root.interval;
            if (root._elapsed >= root.longInterval) {
                root._elapsed = 0;
                root.longTick();
            }
        }
    }
}
