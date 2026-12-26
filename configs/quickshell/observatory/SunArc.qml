import QtQuick
import qs
import qs.components
import qs.services

// Today's sun over the horizon, midnight to midnight, between its June and December paths.
Item {
    id: root

    readonly property real horizon: 74
    // Same scale all year, so the arc grows and shrinks with the seasons.
    readonly property real peak: Math.max(...[Sun.tilt, -Sun.tilt].map(d => Sun.altitude(Sun.noonMinutes, d)))
    readonly property real noonX: xOf(Sun.noonMinutes)

    function xOf(minutes) {
        return minutes / 1440 * width;
    }

    function yOf(altitude) {
        return horizon - altitude / peak * (horizon - 2);
    }

    implicitHeight: horizon + 28

    Canvas {
        id: canvas
        anchors.fill: parent

        // Stretches of the path above the horizon, as lists of points.
        function runs(declination) {
            const out = [];
            let run = null;
            for (let m = 0; m <= 1440; m += 5) {
                const a = Sun.altitude(m, declination);
                if (a < 0) {
                    run = null;
                    continue;
                }
                if (!run)
                    out.push(run = []);
                run.push([root.xOf(m), root.yOf(a)]);
            }
            return out;
        }

        function trace(ctx, points) {
            ctx.beginPath();
            points.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]));
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = Theme.alpha(Theme.gray, 0.3);
            for (const d of [Sun.tilt, -Sun.tilt])
                for (const run of runs(d))
                    run.filter((_, i) => i % 2 === 0).forEach(p => ctx.fillRect(p[0], p[1], 1, 1));
            for (const run of runs(Sun.declination)) {
                trace(ctx, run);
                ctx.strokeStyle = Theme.orange;
                ctx.lineWidth = 1.5;
                ctx.stroke();
                ctx.lineTo(run[run.length - 1][0], root.horizon);
                ctx.lineTo(run[0][0], root.horizon);
                ctx.fillStyle = Theme.alpha(Theme.orange, 0.2);
                ctx.fill();
            }
            ctx.fillStyle = Theme.alpha(Theme.gray, 0.28);
            ctx.fillRect(0, root.horizon, width, 1);
        }

        Connections {
            target: Sun
            function onDeclinationChanged() {
                canvas.requestPaint();
            }
        }
    }

    // The sun now; at night it waits just under the horizon.
    Rectangle {
        id: now
        readonly property color tone: Sun.isDay ? Theme.orange : "#9fb4e0"
        x: root.xOf(Sun.nowMinutes) - width / 2
        y: Math.min(root.yOf(Sun.altitude(Sun.nowMinutes, Sun.declination)), root.horizon + 7) - height / 2
        width: 16
        height: 16
        radius: 8
        color: "transparent"
        border.width: 1
        border.color: Theme.alpha(tone, 0.45)

        Rectangle {
            anchors.centerIn: parent
            width: 7
            height: 7
            radius: 3.5
            color: now.tone
        }
    }

    component Caption: Label {
        y: root.horizon + 12
        font.pixelSize: Theme.smallSize
        color: Theme.g70
    }

    Caption {
        id: rise
        visible: Sun.valid
        // Pushed aside when the day is too short to fit its length between the two times.
        x: Math.min(root.xOf(Sun.minutesOf(Sun.sunrise)), length.x - 14) - width
        text: "↑ " + Qt.formatTime(Sun.sunrise, "hh:mm")
    }
    Row {
        id: length
        x: root.noonX - width / 2
        y: root.horizon + 12
        spacing: 7

        Label {
            text: Sun.polar === "day" ? "sun up all day" : Sun.polar === "night" ? "no sunrise today" : Sun.lengthText
            font.pixelSize: Theme.smallSize
            color: Theme.g70
        }
        Label {
            visible: Sun.valid
            text: Sun.deltaText
            font.pixelSize: Theme.smallSize
            color: Theme.g45
        }
    }
    Caption {
        visible: Sun.valid
        x: Math.max(root.xOf(Sun.minutesOf(Sun.sunset)), length.x + length.width + 14)
        text: "↓ " + Qt.formatTime(Sun.sunset, "hh:mm")
    }
}
