pragma Singleton

import QtQuick
import Quickshell

Singleton {
    readonly property color background: "#0b1220"
    readonly property color raised: "#14213d"
    readonly property color text: "#e5e5e5"
    readonly property color dim: "#99a0ae"
    readonly property color accent: "#fca311"
    readonly property color alert: "#ff6961"

    readonly property string font: "IBM Plex Mono"
    readonly property int fontSize: 13
    readonly property int smallSize: 11
    readonly property int barHeight: 28
}
