.import "shapes.js" as Shapes

// The power menu's line of stars, one per action, on a 2D canvas centred on the button. It is
// drawn upward as `t` goes from 0 (closed) to 1 (open), lighting each star it reaches.

// Nearest first; the wider step separates what ends the session.
const STARS = [[-7, -66], [7, -110], [-11, -178], [4, -222], [-4, -266]];
const LINE = [[0, -Shapes.STEM_FROM], [0, -Shapes.STEM_FROM - Shapes.STEM]].concat(STARS);
// Where the line starts, clear of the shape the button has become.
const START = 28;

function _length(points) {
    let sum = 0;
    for (let i = 1; i < points.length; i++)
        sum += Math.hypot(points[i][0] - points[i - 1][0], points[i][1] - points[i - 1][1]);
    return sum;
}

// Distance along LINE to star i.
function reach(i) {
    return _length(LINE.slice(0, i + 3));
}

// Distance along LINE of its growing end.
function tip(t) {
    return Shapes.mix(Shapes.STEM, _length(LINE), Shapes.smooth(t));
}

// 0 … 1 as the line arrives at star i.
function lit(t, i) {
    return Shapes.part(tip(t), reach(i) - 22, reach(i));
}

function _span(ctx, from, to) {
    let at = 0, drawing = false;
    ctx.beginPath();
    for (let i = 1; i < LINE.length; i++) {
        const a = LINE[i - 1], b = LINE[i], len = _length([a, b]);
        const u = Math.max(0, (from - at) / len), v = Math.min(1, (to - at) / len);
        if (v > u) {
            const p = Shapes.between(a, b, u), q = Shapes.between(a, b, v);
            if (!drawing)
                ctx.moveTo(p[0], p[1]);
            drawing = true;
            ctx.lineTo(q[0], q[1]);
        }
        at += len;
    }
    if (drawing)
        ctx.stroke();
}

// s: { t, selected (-1 none), hold (0 … 1), stem, ink, accent, star, line }, the last four as
// CSS colours. With `stem`, the power symbol's stem is the line's flying end.
function draw(ctx, s) {
    const head = tip(s.t), start = s.stem ? Shapes.STEM : START;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    ctx.lineWidth = 1;
    ctx.strokeStyle = s.line;
    _span(ctx, start, head);
    if (s.selected >= 0) {
        const end = Math.min(head, reach(s.selected));
        ctx.strokeStyle = s.accent;
        ctx.globalAlpha = 0.55;
        _span(ctx, start, end);
        ctx.globalAlpha = 1;
        ctx.lineWidth = 3;
        _span(ctx, start, Shapes.mix(start, end, s.hold));
    }

    if (s.stem && s.t > 0) {
        // Fades into the last star once it arrives.
        ctx.lineWidth = 1.75;
        ctx.strokeStyle = s.ink;
        ctx.globalAlpha = 1 - Shapes.part(s.t, 0.85, 1);
        _span(ctx, head - Shapes.STEM, head);
        ctx.globalAlpha = 1;
    }

    for (let i = 0; i < STARS.length; i++) {
        const [x, y] = STARS[i], on = lit(s.t, i), selected = i === s.selected;
        if (on === 0)
            continue;
        const flash = s.t < 1 ? Math.sin(Shapes.part(head, reach(i) - 8, reach(i) + 60) * Math.PI) : 0;
        Shapes.dot(ctx, x, y, (selected ? 4 : 3) * on + 1.5 * flash, selected ? s.accent : s.star);
        if (selected) {
            ctx.lineWidth = 1;
            ctx.strokeStyle = s.accent;
            ctx.globalAlpha = 0.5;
            ctx.beginPath();
            ctx.arc(x, y, 9, 0, 2 * Math.PI, false);
            ctx.stroke();
            ctx.globalAlpha = 1;
        }
    }
}
