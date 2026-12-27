import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services

// Finds and starts applications; before typing it lists the ones used most.
PanelWindow {
    id: root

    property bool open: false
    property var results: []
    property int selected: 0

    function toggle() {
        open = !open;
    }

    function search() {
        selected = 0;
        results = Apps.search(input.text);
    }

    function move(by) {
        if (results.length > 0)
            selected = (selected + by + results.length) % results.length;
    }

    function run(item) {
        if (!open || !item)
            return;
        open = false;
        Apps.run(item);
    }

    onOpenChanged: {
        if (!open)
            return;
        screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null;
        input.text = "";
        search();
        input.forceActiveFocus();
    }
    // Loads the applications and their use now rather than at the first opening.
    Component.onCompleted: Apps.search("")

    visible: open
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-launcher"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "#99000000"

    MouseArea {
        anchors.fill: parent
        onClicked: root.open = false
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.2)
        width: 480
        height: content.implicitHeight + 24
        color: Theme.background
        border.width: 1
        border.color: Theme.raised

        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: content
            x: 12
            y: 12
            width: parent.width - 24
            spacing: 6

            Rectangle {
                width: parent.width
                height: 34
                color: Theme.raised

                TextInput {
                    id: input
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    clip: true
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    onTextEdited: root.search()

                    Keys.onEscapePressed: root.open = false
                    Keys.onUpPressed: root.move(-1)
                    Keys.onDownPressed: root.move(1)
                    Keys.onReturnPressed: e => {
                        if (!e.isAutoRepeat)
                            root.run(root.results[root.selected]);
                    }
                }
            }

            Repeater {
                model: root.results

                delegate: Button {
                    required property var modelData
                    required property int index

                    width: content.width
                    text: modelData.name
                    selected: root.selected === index
                    onClicked: root.run(modelData)
                }
            }
        }
    }
}
