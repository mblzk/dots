import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.components

// Workspaces 1–10 as a constellation: a star per workspace, sized by its window count,
// lines joining the occupied ones, and an orange marker on this monitor's workspace.
Item {
    id: root

    required property ShellScreen screen
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    readonly property int activeId: monitor?.activeWorkspace?.id ?? Hyprland.focusedWorkspace?.id ?? 1
    readonly property var jitter: [1, -5, 4, -2, 6, -6, 2, 5, -4, 3]
    readonly property var workspaces: {
        const byId = {};
        for (const ws of Hyprland.workspaces.values)
            if (ws.id >= 1 && ws.id <= 10)
                byId[ws.id] = ws;
        return byId;
    }
    readonly property var counts: Array.from({
        length: 10
    }, (_, i) => workspaces[i + 1]?.toplevels.values.length ?? 0)
    readonly property bool activeShown: activeId >= 1 && activeId <= 10
    property int hoveredId: 0
    property int _prevId: 0
    // IPC fills in the monitor's workspace shortly after start; no trail for that first change.
    property bool _settled: false

    function goTo(target) {
        // Lua-mode Hyprland rejects the legacy "workspace N" dispatcher syntax.
        Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.focus({ workspace = ${JSON.stringify(target)} })` : `workspace ${target}`);
    }

    function starX(id) {
        return 14 + (id - 1) * 25;
    }

    function starY(id) {
        return 16 + jitter[id - 1] * 0.75;
    }

    function summary(id) {
        const ws = workspaces[id], tally = {};
        if (!ws)
            return "empty";
        for (const t of ws.toplevels.values) {
            const app = t.wayland?.appId || t.lastIpcObject?.class || "?";
            tally[app] = (tally[app] ?? 0) + 1;
        }
        const parts = Object.entries(tally).map(([a, n]) => n > 1 ? `${a} ×${n}` : a);
        return parts.length ? parts.join(" · ") : "empty";
    }

    onActiveIdChanged: {
        if (_settled && _prevId >= 1 && _prevId <= 10 && activeShown && _prevId !== activeId) {
            const dx = starX(activeId) - starX(_prevId), dy = starY(activeId) - starY(_prevId);
            trail.createObject(root, {
                x: starX(_prevId),
                y: starY(_prevId),
                width: Math.hypot(dx, dy),
                rotation: Math.atan2(dy, dx) * 180 / Math.PI
            });
        }
        _prevId = activeId;
        lines.requestPaint();
    }
    onCountsChanged: lines.requestPaint()
    // Window positions are only as fresh as the last request.
    onHoveredIdChanged: if (hoveredId > 0)
        Hyprland.refreshToplevels()
    Component.onCompleted: _prevId = activeId

    Timer {
        running: true
        interval: 1500
        onTriggered: root._settled = true
    }

    implicitWidth: 256
    implicitHeight: Theme.barHeight

    Canvas {
        id: lines
        anchors.fill: parent

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const lit = [];
            for (let id = 1; id <= 10; id++)
                if (root.counts[id - 1] > 0 || id === root.activeId)
                    lit.push(id);
            ctx.strokeStyle = Theme.g12;
            ctx.lineWidth = 1;
            ctx.beginPath();
            lit.forEach((id, i) => i ? ctx.lineTo(root.starX(id), root.starY(id)) : ctx.moveTo(root.starX(id), root.starY(id)));
            ctx.stroke();
        }
    }

    Repeater {
        model: 10

        delegate: Item {
            id: star

            required property int index
            readonly property int wsId: index + 1
            readonly property int n: root.counts[index]
            readonly property real size: n > 0 ? 3 + Math.min(n, 3) : 2

            Rectangle {
                x: root.starX(star.wsId) - width / 2
                y: root.starY(star.wsId) - height / 2
                width: star.size
                height: star.size
                radius: width / 2
                color: root.workspaces[star.wsId]?.urgent ? Theme.red : star.n > 0 ? Theme.alpha(Theme.gray, 0.78) : Theme.alpha(Theme.gray, 0.2)
            }

            Label {
                x: root.starX(star.wsId) - width / 2
                y: root.height - height
                text: star.wsId
                font.pixelSize: 8
                color: Theme.g45
                opacity: hover.containsMouse ? 1 : 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: 200
                    }
                }
            }
        }
    }

    Rectangle {
        visible: root.activeShown
        x: root.starX(root.activeShown ? root.activeId : 1) - 3
        y: root.starY(root.activeShown ? root.activeId : 1) - 3
        width: 6
        height: 6
        radius: 3
        color: Theme.orange

        Behavior on x {
            NumberAnimation {
                duration: 450
                easing.type: Easing.OutCubic
            }
        }
        Behavior on y {
            NumberAnimation {
                duration: 450
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: 14
            height: 14
            radius: 7
            color: "transparent"
            border.width: 1
            border.color: Theme.alpha(Theme.orange, 0.3)
        }
    }

    Component {
        id: trail

        Rectangle {
            id: streak
            height: 1
            transformOrigin: Item.Left
            antialiasing: true
            opacity: 0.9
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0
                    color: Theme.alpha(Theme.orange, 0)
                }
                GradientStop {
                    position: 1
                    color: Theme.alpha(Theme.orange, 0.85)
                }
            }

            NumberAnimation on opacity {
                to: 0
                duration: 600
                easing.type: Easing.OutQuad
                onFinished: streak.destroy()
            }
        }
    }

    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: m => root.hoveredId = Math.max(1, Math.min(10, Math.round((m.x - 14) / 25) + 1))
        onExited: root.hoveredId = 0
        onClicked: if (root.hoveredId > 0)
            root.goTo(root.hoveredId)
        onWheel: w => {
            if (w.angleDelta.y !== 0)
                root.goTo(w.angleDelta.y > 0 ? "e-1" : "e+1");
        }
    }

    PopupWindow {
        visible: root.hoveredId > 0
        anchor.item: root
        anchor.rect.x: root.starX(Math.max(1, root.hoveredId)) - 12
        anchor.rect.y: root.height + 6
        implicitWidth: tip.implicitWidth + 18
        implicitHeight: tip.implicitHeight + (map.visible ? 14 : 10)
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            color: Theme.readoutBg
            border.width: 1
            border.color: Theme.g12

            Column {
                id: tip
                x: 9
                y: 5
                spacing: 7

                Row {
                    spacing: 6

                    Label {
                        text: String(Math.max(1, root.hoveredId)).padStart(2, "0")
                        color: Theme.orange
                        font.pixelSize: Theme.smallSize
                    }
                    Label {
                        text: root.summary(Math.max(1, root.hoveredId))
                        color: Theme.g70
                        font.pixelSize: Theme.smallSize
                    }
                }
                WorkspaceMap {
                    id: map
                    workspace: root.workspaces[root.hoveredId] ?? null
                }
            }
        }
    }
}
