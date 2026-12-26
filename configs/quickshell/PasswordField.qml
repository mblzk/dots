import QtQuick
import qs

FocusScope {
    id: root

    property string prompt: "Password"
    property alias text: input.text
    property alias echoMode: input.echoMode

    signal accepted

    function clear() {
        input.clear();
    }

    implicitHeight: 34

    Rectangle {
        anchors.fill: parent
        color: Theme.raised
        border.width: 1
        border.color: input.activeFocus ? Theme.accent : "transparent"
    }
    Label {
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text === ""
        text: root.prompt
        color: Theme.dim
    }
    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        verticalAlignment: TextInput.AlignVCenter
        focus: true
        clip: true
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        echoMode: TextInput.Password
        onAccepted: root.accepted()
        // A held key must not send try after try, which can lock the account.
        Keys.onPressed: e => e.accepted = e.isAutoRepeat && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
    }
}
