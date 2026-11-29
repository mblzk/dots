import QtQuick
import qs

// Battery level (top) and power draw (bottom) on one time axis: the last 4 hours, then a
// dashed projection to empty at the recent average draw. One crosshair reads both plots.
Item {
    id: root

    // [{ t (ms), percent, watts, onAC }], oldest first, from BatteryHistory.
    property var bins: []
    property real percent: 0
    property bool projecting: false
    property real etaMinutes: 0
    property real avgWatts: 0
    // Charge limit in percent; 0 or 100 hides the line.
    property int limit: 0
    property bool labels: true
    property real topHeight: 86
    property real drawHeight: 32

    readonly property real gap: drawHeight > 0 ? 16 : 0
    readonly property real past: 240
    // The projection gets at most 1.5× the history's width; a long ETA ends mid-height instead.
    readonly property real projected: projecting ? Math.min(Math.max(0, etaMinutes), past * 1.5) : 0
    readonly property real span: past + projected
    readonly property real drawMax: niceMax(Math.max(1, avgWatts, ...bins.map(b => isFinite(b.watts) ? b.watts : 0)))
    property real now: Date.now()
    property real hoverMin: NaN

    function niceMax(v) {
        const e = Math.pow(10, Math.floor(Math.log10(v))), f = v / e;
        return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * e;
    }
    function xOf(minutes) {
        return (minutes + past) / span * width;
    }
    function yOf(p) {
        return topHeight - Math.max(0, Math.min(100, p)) / 100 * topHeight;
    }
    function dOf(w) {
        return topHeight + gap + drawHeight - Math.max(0, Math.min(w, drawMax)) / drawMax * drawHeight;
    }
    function minutesOf(b) {
        return (b.t - now) / 60000;
    }
    function fmtTime(minutes) {
        return Qt.formatTime(new Date(now + minutes * 60000), "hh:mm");
    }
    function dur(m) {
        m = Math.round(Math.abs(m));
        return m < 60 ? m + "m" : Math.floor(m / 60) + "h " + String(m % 60).padStart(2, "0") + "m";
    }

    onBinsChanged: {
        now = Date.now();
        canvas.requestPaint();
    }
    onPercentChanged: canvas.requestPaint()
    onEtaMinutesChanged: canvas.requestPaint()
    onLimitChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    implicitHeight: topHeight + gap + drawHeight

    Canvas {
        id: canvas
        anchors.fill: parent

        function dashed(ctx, x0, y0, x1, y1, on, off) {
            const len = Math.hypot(x1 - x0, y1 - y0), ux = (x1 - x0) / len, uy = (y1 - y0) / len;
            ctx.beginPath();
            for (let d = 0; d < len; d += on + off) {
                ctx.moveTo(x0 + ux * d, y0 + uy * d);
                const e = Math.min(len, d + on);
                ctx.lineTo(x0 + ux * e, y0 + uy * e);
            }
            ctx.stroke();
        }

        onPaint: {
            const ctx = getContext("2d"), w = width, h1 = root.topHeight;
            ctx.reset();
            ctx.lineWidth = 1;
            if (root.labels) {
                ctx.strokeStyle = Theme.alpha(Theme.gray, 0.05);
                for (const f of [0.25, 0.5, 0.75]) {
                    ctx.beginPath();
                    ctx.moveTo(0, Math.round(h1 * f) + 0.5);
                    ctx.lineTo(w, Math.round(h1 * f) + 0.5);
                    ctx.stroke();
                }
            }
            if (root.limit > 0 && root.limit < 100) {
                ctx.strokeStyle = Theme.alpha(Theme.orange, 0.45);
                dashed(ctx, 0, root.yOf(root.limit) + 0.5, w, root.yOf(root.limit) + 0.5, 2, 3);
            }
            const pts = root.bins.filter(b => isFinite(b.percent)).map(b => [root.xOf(root.minutesOf(b)), root.yOf(b.percent)]);
            pts.push([root.xOf(0), root.yOf(root.percent)]);
            if (pts.length > 1) {
                ctx.beginPath();
                pts.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]));
                ctx.lineTo(pts[pts.length - 1][0], h1);
                ctx.lineTo(pts[0][0], h1);
                ctx.closePath();
                ctx.fillStyle = Theme.alpha(Theme.gray, 0.06);
                ctx.fill();
                ctx.beginPath();
                pts.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]));
                ctx.strokeStyle = Theme.alpha(Theme.gray, 0.75);
                ctx.lineWidth = root.labels ? 1.2 : 1;
                ctx.stroke();
            }
            if (root.projecting) {
                ctx.strokeStyle = Theme.orange;
                ctx.lineWidth = root.labels ? 1.2 : 1;
                dashed(ctx, root.xOf(0), root.yOf(root.percent), w, root.yOf(root.percent * (1 - root.projected / Math.max(1, root.etaMinutes))), 4, 3);
            }
            ctx.lineWidth = 1;
            ctx.fillStyle = Theme.alpha(Theme.gray, 0.15);
            ctx.fillRect(0, h1 - 1, w, 1);
            ctx.fillStyle = Theme.alpha(Theme.gray, 0.2);
            ctx.fillRect(Math.round(root.xOf(0)), 0, 1, height);
            ctx.beginPath();
            ctx.arc(root.xOf(0), root.yOf(root.percent), root.labels ? 3 : 2.5, 0, 2 * Math.PI);
            ctx.fillStyle = Theme.orange;
            ctx.fill();

            if (root.drawHeight <= 0)
                return;
            const base = h1 + root.gap + root.drawHeight;
            const dp = root.bins.filter(b => b.onAC || isFinite(b.watts)).map(b => [root.xOf(root.minutesOf(b)), root.dOf(b.onAC ? 0 : b.watts)]);
            if (dp.length > 1) {
                ctx.beginPath();
                dp.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]));
                ctx.lineTo(dp[dp.length - 1][0], base);
                ctx.lineTo(dp[0][0], base);
                ctx.closePath();
                ctx.fillStyle = Theme.alpha(Theme.orange, 0.12);
                ctx.fill();
                ctx.beginPath();
                dp.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]));
                ctx.strokeStyle = Theme.orange;
                ctx.stroke();
            }
            if (root.projecting) {
                ctx.strokeStyle = Theme.alpha(Theme.orange, 0.5);
                dashed(ctx, root.xOf(0), root.dOf(root.avgWatts), w, root.dOf(root.avgWatts), 2, 3);
            }
            ctx.fillStyle = Theme.alpha(Theme.gray, 0.15);
            ctx.fillRect(0, base - 1, w, 1);
        }
    }

    component AxisLabel: Label {
        color: Theme.alpha(Theme.gray, 0.3)
        font.pixelSize: Theme.labelSize
    }

    AxisLabel {
        visible: root.labels
        anchors.right: parent.right
        text: "100%"
    }
    AxisLabel {
        visible: root.labels && root.drawHeight > 0
        x: 2
        y: root.topHeight + root.gap
        text: root.drawMax + " W"
    }
    AxisLabel {
        visible: root.labels
        y: root.height + 3
        text: "−4h"
    }
    AxisLabel {
        visible: root.labels
        x: root.xOf(0) - width / 2
        y: root.height + 3
        text: "now"
        color: Theme.alpha(Theme.gray, 0.5)
    }
    AxisLabel {
        visible: root.labels && root.projecting
        anchors.right: parent.right
        y: root.height + 3
        text: (root.projected < root.etaMinutes ? "empty " : "") + root.fmtTime(root.etaMinutes)
        color: Theme.alpha(Theme.orange, 0.8)
    }

    // Hover: the bin under the cursor in the past, or the projection in the future.
    readonly property var _hover: {
        if (isNaN(hoverMin))
            return null;
        if (hoverMin <= 0 || !projecting) {
            let best = null;
            for (const b of bins)
                if (!best || Math.abs(minutesOf(b) - hoverMin) < Math.abs(minutesOf(best) - hoverMin))
                    best = b;
            if (!best)
                return null;
            const m = minutesOf(best), rows = [["battery", isFinite(best.percent) ? best.percent.toFixed(0) + "%" : "—", Theme.alpha(Theme.gray, 0.75)]];
            if (drawHeight > 0)
                rows.push(["draw", best.onAC ? "on AC" : isFinite(best.watts) ? best.watts.toFixed(1) + " W" : "—", Theme.orange]);
            return {
                x: xOf(m),
                dots: [isFinite(best.percent) ? yOf(best.percent) : NaN, drawHeight > 0 && !best.onAC && isFinite(best.watts) ? dOf(best.watts) : NaN],
                title: fmtTime(m) + " · " + dur(m) + " ago",
                rows: rows
            };
        }
        const p = Math.max(0, percent * (1 - hoverMin / Math.max(1, etaMinutes)));
        return {
            x: xOf(hoverMin),
            dots: [yOf(p), NaN],
            title: fmtTime(hoverMin) + " · in " + dur(hoverMin),
            rows: [["battery", "≈ " + p.toFixed(0) + "%", Theme.orange]].concat(drawHeight > 0 ? [["draw", "≈ " + avgWatts.toFixed(1) + " W", Theme.orange]] : [])
        };
    }

    Rectangle {
        visible: root._hover !== null
        x: Math.round(root._hover?.x ?? 0)
        width: 1
        height: root.height
        color: Theme.alpha(Theme.gray, 0.45)
    }
    Repeater {
        model: root._hover ? root._hover.dots : []

        delegate: Rectangle {
            required property real modelData
            required property int index
            visible: isFinite(modelData)
            x: (root._hover?.x ?? 0) - 4
            y: modelData - 4
            width: 8
            height: 8
            radius: 4
            color: index === 0 ? Theme.alpha(Theme.gray, 0.9) : Theme.orange
            border.width: 1.5
            border.color: Theme.readoutBg
        }
    }
    Readout {
        visible: root._hover !== null
        z: 100
        title: root._hover?.title ?? ""
        rows: root._hover?.rows ?? []
        x: Math.max(-10, Math.min(root.width - width + 10, (root._hover?.x ?? 0) - width / 2))
        y: -height - 8
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.CrossCursor
        onPositionChanged: m => root.hoverMin = -root.past + Math.max(0, Math.min(1, m.x / width)) * root.span
        onExited: root.hoverMin = NaN
    }
}
