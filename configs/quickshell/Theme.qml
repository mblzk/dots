pragma Singleton

import QtQuick
import Quickshell

Singleton {
    readonly property color black: "#000000"
    readonly property color lblack: "#14213d"
    readonly property color orange: "#fca311"
    readonly property color gray: "#e5e5e5"
    readonly property color red: "#ff6961"
    readonly property color green: "#77dd77"

    readonly property string font: "Hack"
    readonly property int fontSize: 16
    readonly property int iconSize: 17
    readonly property int barHeight: 32
    readonly property int radius: 4
    readonly property int spacing: 5

    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }
}
