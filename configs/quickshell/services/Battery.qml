pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower

Singleton {
    id: root

    readonly property var dev: UPower.displayDevice
    readonly property bool available: UPower.devices.values.some(d => d.isLaptopBattery)
    readonly property int percent: Math.round(dev.percentage * 100)
    readonly property bool charging: dev.state === UPowerDeviceState.Charging
    readonly property bool discharging: dev.state === UPowerDeviceState.Discharging
    readonly property bool low: discharging && percent <= 20
    // UPower reports a positive rate while discharging despite the docs; take the magnitude.
    readonly property real watts: Math.abs(dev.changeRate)
    readonly property real secondsLeft: charging ? dev.timeToFull : dev.timeToEmpty

    readonly property var thresholds: [5, 15]
    property int _notifiedAt: 101

    function formatDuration(s) {
        if (s <= 0)
            return "";
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        return h > 0 ? `${h}h ${m}m` : `${m}m`;
    }

    function _check() {
        if (!available || !dev.ready)
            return;
        if (!discharging) {
            _notifiedAt = 101;
            return;
        }
        for (const t of thresholds) {
            if (percent <= t && _notifiedAt > t) {
                _notifiedAt = t;
                Quickshell.execDetached(["notify-send", "-a", "Battery", "-u", t <= 5 ? "critical" : "normal", "Battery low", `${percent}% remaining`]);
                return;
            }
        }
    }

    onPercentChanged: _check()
    onDischargingChanged: _check()
    onAvailableChanged: _check()

    Connections {
        target: root.dev
        function onReadyChanged() {
            root._check();
        }
    }
}
