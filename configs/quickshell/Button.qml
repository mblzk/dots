import QtQuick
import qs

Rectangle {
    id: root

    required property string text
    // Asks for a second press before it does anything.
    property bool confirm: false
    property bool selected: false
    property bool armed: false

    signal clicked

    function press() {
        if (confirm && !armed) {
            armed = true;
            return;
        }
        armed = false;
        clicked();
    }

    implicitWidth: label.implicitWidth + 24
    implicitHeight: label.implicitHeight + 12
    color: selected || hover.hovered ? Qt.lighter(Theme.raised, 1.4) : Theme.raised

    Label {
        id: label
        anchors.centerIn: parent
        width: Math.min(implicitWidth, root.width - 24)
        maximumLineCount: 1
        elide: Text.ElideRight
        text: root.armed ? `${root.text}: press again` : root.text
        color: root.armed ? Theme.alert : Theme.text
    }
    HoverHandler {
        id: hover
        onHoveredChanged: if (!hovered)
            root.armed = false
    }
    TapHandler {
        onTapped: root.press()
    }
}
