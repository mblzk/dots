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

    // Text and lines on the dark surfaces, strongest to faintest.
    readonly property color g90: alpha(gray, 0.9)
    readonly property color g70: alpha(gray, 0.7)
    readonly property color g45: alpha(gray, 0.45)
    readonly property color g25: alpha(gray, 0.25)
    readonly property color g12: alpha(gray, 0.12)
    readonly property color g07: alpha(gray, 0.07)
    readonly property color g04: alpha(gray, 0.04)

    readonly property color barBg: Qt.rgba(3 / 255, 5 / 255, 11 / 255, 0.96)
    readonly property color panelBg: Qt.rgba(5 / 255, 8 / 255, 17 / 255, 1)
    readonly property color readoutBg: "#04070e"

    // IBM Plex Mono runs small, so sizes sit one step above the Hack-era values.
    readonly property string font: "IBM Plex Mono"
    readonly property string iconFont: "Symbols Nerd Font Mono"
    readonly property int fontSize: 13
    readonly property int iconSize: 15
    readonly property int labelSize: 10
    readonly property int headerSize: 11
    readonly property int smallSize: 12
    readonly property int bigSize: 28
    readonly property int barHeight: 32
    readonly property int panelWidth: 400
    readonly property int panelPadding: 18
    readonly property int radius: 4
    readonly property int spacing: 5

    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }
}
