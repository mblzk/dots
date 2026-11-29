import QtQuick
import Quickshell
import qs

// Time-series chart with a zero-based y axis and a hover readout.
// mode "line": every series is a line over one shared scale.
// mode "mirror": series[0] as bars above the midline, series[1] below, each on its own scale.
Item {
    id: root

    // [{ values: [], color, fill, name, fmt: v => string }]
    property var series: []
    property var times: []
    // Samples the x axis holds; shorter histories are drawn right-aligned (newest at the right edge).
    property int capacity: 90
    property string mode: "line"
    // Fixed top of the scale; 0 picks a round number above the data.
    property real max: 0
    property real floor: 1
    property var nice: niceMax
    property bool grid: false
    property real lineWidth: 1.2
    // Formats the scale top for the corner label(s); null hides them.
    property var axisFmt: null
    property var timeFmt: t => Qt.formatTime(new Date(t), "hh:mm:ss")
    // Readout in its own popup window, for charts sitting in the bar.
    property bool popupReadout: false
    property int cursorShape: Qt.CrossCursor

    readonly property var maxes: {
        const top = vals => Math.max(floor, ...vals.filter(v => isFinite(v)));
        if (mode === "mirror")
            return series.map(s => max > 0 ? max : nice(top(s.values ?? [])));
        const all = [].concat(...series.map(s => s.values ?? []));
        const m = max > 0 ? max : nice(top(all));
        return series.map(() => m);
    }
    readonly property int count: series.length ? (series[0].values ?? []).length : 0
    readonly property real step: mode === "mirror" ? width / capacity : width / Math.max(1, capacity - 1)
    readonly property int hoverIndex: hover.containsMouse && count > 0 ? _indexAt(hover.mouseX) : -1

    function niceMax(v) {
        if (!(v > 0))
            return 1;
        const e = Math.pow(10, Math.floor(Math.log10(v))), f = v / e;
        return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * e;
    }

    function xAt(i) {
        return mode === "mirror" ? width - (count - i) * step : width - (count - 1 - i) * step;
    }

    function yAt(si, v) {
        const m = maxes[si] || 1;
        if (mode === "mirror") {
            const half = height / 2;
            return si === 0 ? half - Math.min(v, m) / m * half : half + 1 + Math.min(v, m) / m * (half - 1);
        }
        return height - Math.min(Math.max(v, 0), m) / m * height;
    }

    function _indexAt(x) {
        const i = mode === "mirror" ? Math.floor((x - xAt(0)) / step) : Math.round((x - xAt(0)) / step);
        return Math.max(0, Math.min(count - 1, i));
    }

    function _repaint() {
        if (visible)
            canvas.requestPaint();
    }

    onSeriesChanged: Qt.callLater(_repaint)
    onWidthChanged: Qt.callLater(_repaint)
    onVisibleChanged: Qt.callLater(_repaint)

    Canvas {
        id: canvas
        anchors.fill: parent

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width, h = height;
            ctx.lineWidth = 1;
            if (root.grid) {
                ctx.strokeStyle = Theme.alpha(Theme.gray, 0.05);
                for (const f of [0.25, 0.5, 0.75]) {
                    ctx.beginPath();
                    ctx.moveTo(0, Math.round(h * f) + 0.5);
                    ctx.lineTo(w, Math.round(h * f) + 0.5);
                    ctx.stroke();
                }
            }
            if (root.mode === "mirror") {
                ctx.fillStyle = Theme.alpha(Theme.gray, 0.1);
                ctx.fillRect(0, Math.floor(h / 2), w, 1);
                root.series.forEach((s, si) => {
                    ctx.fillStyle = s.fill ?? s.color;
                    (s.values ?? []).forEach((v, i) => {
                        const x = root.xAt(i), y = root.yAt(si, v), y0 = si === 0 ? h / 2 : h / 2 + 1;
                        ctx.fillRect(x, Math.min(y, y0), Math.max(1, root.step - 1.5), Math.abs(y - y0));
                    });
                });
                return;
            }
            root.series.forEach((s, si) => {
                const vals = s.values ?? [];
                if (vals.length < 2)
                    return;
                ctx.beginPath();
                vals.forEach((v, i) => i ? ctx.lineTo(root.xAt(i), root.yAt(si, v)) : ctx.moveTo(root.xAt(i), root.yAt(si, v)));
                if (s.fill) {
                    ctx.save();
                    ctx.lineTo(root.xAt(vals.length - 1), h);
                    ctx.lineTo(root.xAt(0), h);
                    ctx.closePath();
                    ctx.fillStyle = s.fill;
                    ctx.fill();
                    ctx.restore();
                    ctx.beginPath();
                    vals.forEach((v, i) => i ? ctx.lineTo(root.xAt(i), root.yAt(si, v)) : ctx.moveTo(root.xAt(i), root.yAt(si, v)));
                }
                ctx.strokeStyle = s.color;
                ctx.lineWidth = root.lineWidth;
                ctx.stroke();
            });
            ctx.fillStyle = Theme.alpha(Theme.gray, 0.15);
            ctx.fillRect(0, h - 1, w, 1);
        }
    }

    Label {
        visible: root.axisFmt !== null && root.mode === "line" && root.series.length > 0
        anchors.right: parent.right
        anchors.rightMargin: 2
        y: 0
        text: visible ? root.axisFmt(root.maxes[0]) : ""
        color: Theme.alpha(Theme.gray, 0.3)
        font.pixelSize: Theme.labelSize
    }
    Label {
        visible: root.axisFmt !== null && root.mode === "mirror"
        y: -height - 3
        text: visible ? "↑ " + root.axisFmt(root.maxes[0]) : ""
        color: Theme.alpha(Theme.gray, 0.3)
        font.pixelSize: Theme.labelSize
    }
    Label {
        visible: root.axisFmt !== null && root.mode === "mirror"
        y: root.height + 3
        text: visible ? "↓ " + root.axisFmt(root.maxes[1]) : ""
        color: Theme.alpha(Theme.gray, 0.3)
        font.pixelSize: Theme.labelSize
    }

    // Hover crosshair, dots and readout.
    Rectangle {
        visible: root.hoverIndex >= 0
        x: root.mode === "mirror" ? root.xAt(root.hoverIndex) - 0.75 : Math.round(root.xAt(root.hoverIndex))
        width: root.mode === "mirror" ? root.step : 1
        height: root.height
        color: root.mode === "mirror" ? Theme.alpha(Theme.gray, 0.12) : Theme.alpha(Theme.gray, 0.45)
    }
    Repeater {
        model: root.mode === "line" && root.hoverIndex >= 0 ? root.series : []

        delegate: Rectangle {
            required property var modelData
            required property int index
            readonly property real v: (modelData.values ?? [])[root.hoverIndex] ?? 0

            x: root.xAt(root.hoverIndex) - 4
            y: root.yAt(index, v) - 4
            width: 8
            height: 8
            radius: 4
            color: modelData.color
            border.width: 1.5
            border.color: Theme.readoutBg
        }
    }

    readonly property string _title: hoverIndex >= 0 && times[hoverIndex] !== undefined ? timeFmt(times[hoverIndex]) : ""
    readonly property var _rows: hoverIndex < 0 ? [] : series.map(s => [s.name ?? "", (s.fmt ?? (v => String(v)))((s.values ?? [])[hoverIndex] ?? 0), s.color])
    readonly property real _cx: hoverIndex < 0 ? 0 : (mode === "mirror" ? xAt(hoverIndex) + step / 2 : xAt(hoverIndex))

    Readout {
        id: readoutBox
        visible: !root.popupReadout && root.hoverIndex >= 0
        z: 100
        title: root._title
        rows: root._rows
        x: Math.max(-10, Math.min(root.width - width + 10, root._cx - width / 2))
        y: -height - 8
    }

    PopupWindow {
        visible: root.popupReadout && root.hoverIndex >= 0
        anchor.item: root
        anchor.rect.x: Math.round(root._cx - implicitWidth / 2)
        anchor.rect.y: root.height + 10
        implicitWidth: popupBox.implicitWidth
        implicitHeight: popupBox.implicitHeight
        color: "transparent"

        Readout {
            id: popupBox
            anchors.fill: parent
            title: root._title
            rows: root._rows
        }
    }

    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: root.cursorShape
    }
}
