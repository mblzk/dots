import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services

PanelWindow {
    id: root

    // A click on a bar's own button must reach it, instead of closing the menu for it to reopen.
    property var bars: []
    property bool open: false
    property int selected: 0

    function toggle() {
        open = !open;
    }

    onOpenChanged: {
        selected = 0;
        if (open)
            screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null;
    }

    visible: open
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-power"
    // On demand: with exclusive focus the grab is cleared at once.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: 260
    implicitHeight: list.implicitHeight + 24
    color: Theme.background

    HyprlandFocusGrab {
        windows: [root, ...root.bars]
        active: root.open
        onCleared: root.open = false
    }

    Column {
        id: list
        x: 12
        y: 12
        width: parent.width - 24
        spacing: 6
        focus: true

        Keys.onEscapePressed: root.open = false
        Keys.onUpPressed: root.selected = Math.max(0, root.selected - 1)
        Keys.onDownPressed: root.selected = Math.min(buttons.count - 1, root.selected + 1)
        Keys.onReturnPressed: e => {
            if (!e.isAutoRepeat)
                buttons.itemAt(root.selected).press();
        }

        Repeater {
            id: buttons
            model: [
                { name: "Lock", run: Session.lock },
                { name: "Suspend", run: Session.suspend },
                { name: "Log out", run: Session.logOut, confirm: true },
                { name: "Reboot", run: Session.reboot, confirm: true },
                { name: "Shut down", run: Session.powerOff, confirm: true }
            ]

            delegate: Button {
                required property var modelData
                required property int index

                width: list.width
                text: modelData.name
                confirm: modelData.confirm ?? false
                selected: root.selected === index
                onSelectedChanged: armed = false
                onClicked: {
                    root.open = false;
                    modelData.run();
                }
            }
        }
    }
}
