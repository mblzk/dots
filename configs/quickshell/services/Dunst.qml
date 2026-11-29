pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool paused: false
    property int waiting: 0

    function toggle() {
        toggleProc.running = true;
    }

    Process {
        id: query
        command: ["sh", "-c", "dunstctl is-paused; dunstctl count waiting"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [p, w] = text.trim().split("\n");
                root.paused = p === "true";
                root.waiting = parseInt(w) || 0;
            }
        }
    }

    Process {
        id: toggleProc
        command: ["dunstctl", "set-paused", "toggle"]
        onExited: query.running = true
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: query.running = true
    }
}
