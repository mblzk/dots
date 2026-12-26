// What the power button turns into while its menu is open: one of `names`, drawn on a 2D
// canvas centred on the button. Every shape grows out of the power symbol, which is what t = 0
// draws, and is a pure function of its state, so opening can reverse from any point.
//
// s: { t      0 closed … 1 open
//      time   seconds spent open, for shapes that keep moving
//      hold   0 … 1, progress of the action being held
//      ink    CSS colour of the symbol's own lines
//      hot    CSS colour of everything the shape adds }

const names = ["liftoff", "hotspot", "wormhole", "lens", "remnant", "veil", "shatter", "plexus"];

const TAU = 2 * Math.PI, UP = -Math.PI / 2;
// The power symbol: a ring open at the top by GAP radians each side, and a stem above the centre.
const RING = 14, GAP = 0.565, STEM_FROM = 3, STEM = 15;

function mix(a, b, t) {
    return a + (b - a) * t;
}

// Progress of t through [a, b], clamped to 0 … 1.
function part(t, a, b) {
    return Math.max(0, Math.min(1, (t - a) / (b - a)));
}

function smooth(t) {
    return t * t * (3 - 2 * t);
}

function polar(r, a) {
    return [r * Math.cos(a), r * Math.sin(a)];
}

function between(p, q, t) {
    return [mix(p[0], q[0], t), mix(p[1], q[1], t)];
}

// Fixed pseudo-random numbers, so a shape looks the same every time.
function _hash(i) {
    const x = Math.sin(i * 127.1 + 11.7) * 43758.5453;
    return x - Math.floor(x);
}

// A growing angle folded to its shortest equivalent, so a shape that has been turning for a
// while unwinds the short way when it closes. `period` is the turn that changes nothing.
function _turn(a, period) {
    a %= period;
    return a > period / 2 ? a - period : a;
}

function segment(ctx, x0, y0, x1, y1) {
    ctx.beginPath();
    ctx.moveTo(x0, y0);
    ctx.lineTo(x1, y1);
    ctx.stroke();
}

function dot(ctx, x, y, r, color) {
    if (r <= 0)
        return;
    ctx.fillStyle = color;
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU, false);
    ctx.fill();
}

function _ring(ctx, r, gap) {
    ctx.beginPath();
    ctx.arc(0, 0, r, UP + gap, UP + TAU - gap, false);
    if (gap <= 0)
        ctx.closePath();
    ctx.stroke();
}

function _hole(ctx, r, alpha) {
    if (alpha > 0)
        dot(ctx, 0, 0, r, "rgba(2, 3, 8, " + alpha + ")");
}

// A line through point(0) … point(1).
function _trace(ctx, steps, point, closed) {
    ctx.beginPath();
    for (let i = 0; i < steps; i++) {
        const p = point(i / (closed ? steps : steps - 1));
        if (i)
            ctx.lineTo(p[0], p[1]);
        else
            ctx.moveTo(p[0], p[1]);
    }
    if (closed)
        ctx.closePath();
    ctx.stroke();
}

// The ring's gap, closing over the first part of the opening.
function _gap(t, until) {
    return GAP * (1 - part(t, 0, until));
}

// The stem shrinking into the centre: k = 0 is the whole stem, 1 none.
function _shrinkStem(ctx, k) {
    if (k < 0.98)
        segment(ctx, 0, -(STEM_FROM + STEM) * (1 - k), 0, -STEM_FROM * (1 - k));
}

// Black hole images: a point behind a lens of Einstein radius `radius` appears pushed outward.
function _bend(x, y, radius) {
    const d = Math.max(0.02, Math.hypot(x, y)), k = (d + Math.sqrt(d * d + 4 * radius * radius)) / 2 / d;
    return [x * k, y * k];
}

// --- liftoff: the ring closes around a dot; the stem flies off along the menu's line, which
// constellation.js draws.

function _liftoff(ctx, s) {
    _ring(ctx, mix(RING, 11, smooth(part(s.t, 0.15, 0.6))), GAP * (1 - smooth(part(s.t, 0.12, 0.45))));
    dot(ctx, 0, 0, 4 * smooth(part(s.t, 0.3, 0.7)), s.hot);
}

// --- hotspot: the ring is a disc seen from above that tips over around a black hole; the stem
// becomes a bright clump racing round it.

// A point on a disc of radius r seen at `tilt` (PI / 2 is from above). Light from behind the
// hole is bent around it, more the deeper it lies, which lifts the far side over the top.
function _discPoint(r, a, tilt) {
    const x = r * Math.cos(a), y = r * Math.sin(a) * Math.sin(tilt);
    const depth = Math.max(0, -Math.sin(a)) * Math.cos(tilt), lens = 0.5 * r + 3;
    if (depth <= 0)
        return [x, y];
    const d = Math.max(0.001, Math.hypot(x, y));
    if (d < 0.01)
        return [0, -lens * Math.sqrt(depth)];
    const k = (d + Math.sqrt(d * d + 4 * lens * lens * depth)) / 2 / d;
    return [x * k, y * k];
}

function _discHalf(ctx, r, tilt, front) {
    // Sampled evenly along the disc and also by apparent direction, or the arc over the top
    // gets corners.
    const n = 36, squash = Math.max(0.02, Math.sin(tilt)), angles = [];
    for (let i = 0; i <= n; i++) {
        const a = i / n * Math.PI;
        angles.push(a);
        if (!front && i > 0 && i < n)
            angles.push(Math.atan2(Math.sin(a) / squash, Math.cos(a)));
    }
    angles.sort((a, b) => a - b);
    _trace(ctx, angles.length, u => _discPoint(r, (front ? 0 : Math.PI) + angles[Math.round(u * (angles.length - 1))], tilt));
}

function _hotspot(ctx, s) {
    const t = smooth(part(s.t, 0.22, 1)), tilt = mix(Math.PI / 2, 0.2, t), gap = _gap(s.t, 0.3);
    const rings = [[mix(RING, 18, t), mix(1, 0.3, t)], [mix(RING, 24, t), mix(1, 0.16, t)]];
    ctx.rotate(-0.2 * t);
    if (t > 0.2)
        ctx.strokeStyle = s.hot;

    if (gap > 0) {
        _trace(ctx, 80, u => _discPoint(rings[0][0], UP + gap + u * (TAU - 2 * gap), tilt));
    } else {
        const half = front => {
            ctx.lineWidth = 1.1;
            for (const [r, alpha] of rings) {
                ctx.globalAlpha = alpha;
                _discHalf(ctx, r, tilt, front);
            }
            ctx.globalAlpha = 1;
        };
        const hole = smooth(part(s.t, 0.35, 0.8));
        half(false);
        if (hole > 0) {
            _hole(ctx, 7.5 * hole, 1);
            ctx.lineWidth = 1.5;
            _ring(ctx, 7.5 * hole, 0);
        }
        half(true);
    }

    // The clump and its trail, from the stem's points; it speeds up and falls in while held.
    const k = smooth(part(s.t, 0, 0.7)), n = 48;
    const head = Math.PI * 0.15 + s.time * 2.6 + s.hold * s.hold * 8, orbit = mix(18, 12, s.hold);
    const point = u => between([0, -STEM_FROM - STEM * (1 - u)], _discPoint(orbit, head - u * 2.6, tilt), k);
    let p = point(0);
    for (let i = 1; i <= n; i++) {
        const q = point(i / n);
        ctx.lineWidth = Math.max(0.25, mix(1.75, 4, k) * (1 - (i - 1) / n * k));
        segment(ctx, p[0], p[1], q[0], q[1]);
        p = q;
    }
}

// --- wormhole: another sky drifts past inside the ring; holding streaks it outward.

function _wormhole(ctx, s) {
    const t = smooth(s.t), r = mix(RING, 16, t), shown = part(s.t, 0.35, 1);
    _shrinkStem(ctx, smooth(part(s.t, 0, 0.4)));
    _hole(ctx, r, t * 0.85);
    _ring(ctx, r, _gap(s.t, 0.3));
    if (shown <= 0)
        return;
    ctx.strokeStyle = s.hot;
    ctx.lineWidth = 1;
    ctx.globalAlpha = 0.4 * shown;
    _ring(ctx, r + 2.4, 0);

    // Inside: stars on a sphere, crowding and shrinking toward its edge.
    for (let i = 0; i < 26; i++) {
        const x = (_hash(i) * 2.8 + s.time * 0.28) % 2.8 - 1.4, y = _hash(i + 50) * 2.2 - 1.1, d = Math.hypot(x, y);
        if (d > 0.97 || d < 0.02)
            continue;
        const a = Math.atan2(y, x), from = RING * Math.sin(d * Math.PI / 2), near = 1 - d * d;
        const p = polar(from, a), q = polar(Math.min(14.5, from + 0.05 + 9 * s.hold * d), a);
        ctx.globalAlpha = shown * (0.35 + 0.65 * near);
        ctx.lineWidth = 1.1 + 1.9 * near * _hash(i + 9);
        segment(ctx, p[0], p[1], q[0], q[1]);
    }

    // Outside: our own stars drifting the other way, parting around the mouth.
    for (let i = 0; i < 9; i++) {
        const p = _bend(34 - (_hash(i + 80) * 68 + s.time * 6) % 68, _hash(i + 120) * 44 - 22, 13), d = Math.hypot(p[0], p[1]);
        ctx.globalAlpha = shown * part(27.5, d, d + 3);
        if (d < 26.5)
            dot(ctx, p[0], p[1], 0.8 + 0.6 * _hash(i), s.hot);
    }
}

// --- lens: a star drifts behind a black hole and its light bends around it, by the point-lens
// equation. Exactly behind, its image is a full ring: the power button's.

function _lens(ctx, s) {
    const gap = _gap(s.t, 0.28), m = smooth(part(s.t, 0.25, 1)), off = m * (1 - smooth(s.hold));
    const x = 13 * Math.sin(s.time * 1.15 + 0.9) * off, y = 7 * Math.cos(s.time * 0.85) * off;
    const size = mix(1.75, 5, m), distance = Math.hypot(x, y);
    _shrinkStem(ctx, smooth(part(s.t, 0, 0.45)));

    if (gap > 0) {
        _ring(ctx, RING, gap);
    } else {
        // In each direction from the hole, how far out the star's near and far edges appear.
        const edge = (a, side) => {
            const across = x * Math.sin(a) - y * Math.cos(a);
            const d = x * Math.cos(a) + y * Math.sin(a) + side * Math.sqrt(Math.max(0, size * size - across * across));
            return polar((d + Math.sqrt(d * d + 4 * RING * RING)) / 2, a);
        };
        // One ring while the star covers the hole's centre, otherwise an image on each side.
        const whole = distance < size, half = whole ? Math.PI : Math.asin(size / distance), n = 80;
        ctx.fillStyle = m > 0.3 ? s.hot : s.ink;
        for (let image = 0; image < (whole ? 1 : 2); image++) {
            const start = Math.atan2(y, x) + image * Math.PI - half;
            ctx.beginPath();
            for (let i = 0; i <= n; i++) {
                const p = edge(start + 2 * half * i / n, 1);
                if (i)
                    ctx.lineTo(p[0], p[1]);
                else
                    ctx.moveTo(p[0], p[1]);
            }
            for (let i = n; i >= 0; i--) {
                const p = edge(start + 2 * half * i / n, -1);
                ctx.lineTo(p[0], p[1]);
            }
            ctx.closePath();
            ctx.fill();
        }
    }

    const hole = part(s.t, 0.4, 0.8);
    if (hole > 0) {
        _hole(ctx, 4 * hole, 1);
        _ring(ctx, 4 * hole, 0);
    }
}

// --- remnant: the symbol collapses to a point and bursts into a ragged, drifting cloud.

function _remnant(ctx, s) {
    const bang = 0.34, left = 1 - smooth(part(s.t, 0, bang)), out = 1 - Math.pow(1 - part(s.t, 0.32, 1), 3);
    if (left > 0.02) {
        _ring(ctx, RING * left, GAP);
        segment(ctx, 0, -(STEM_FROM + STEM) * left, 0, -STEM_FROM * left);
    }
    if (out > 0) {
        ctx.save();
        ctx.rotate(-0.5 * out);
        ctx.strokeStyle = s.hot;
        // Wisps on an uneven, slightly flattened shell, combed outward.
        const n = 46;
        for (let i = 0; i < n; i++) {
            const long = Math.abs(Math.sin(i * 12.9898)), thick = Math.abs(Math.sin(i * 4.137));
            const a = i / n * TAU + 0.1 * Math.sin(i * 9.1), b = a + 0.32 * (thick - 0.5) + 0.05 * Math.sin(s.time * 0.9 + i * 2);
            const far = out * (1 - 0.22 * Math.pow(Math.sin(a), 2)) * (17 + 9 * long + 0.9 * Math.sin(s.time * 1.3 + i)) * (1 - 0.35 * s.hold);
            const near = far * (0.5 + 0.28 * thick), p = polar(near, a), c = polar((near + far) / 2, a), q = polar(far, b);
            ctx.lineWidth = 0.8 + 0.8 * thick;
            ctx.globalAlpha = 0.35 + 0.65 * long;
            ctx.beginPath();
            ctx.moveTo(p[0], p[1]);
            ctx.quadraticCurveTo(c[0], c[1], q[0], q[1]);
            ctx.stroke();
        }
        ctx.restore();
    }
    const core = 3.4 + 0.5 * Math.sin(s.time * 6) * part(s.t, 0.8, 1);
    dot(ctx, 0, 0, s.t < bang ? core * part(s.t, bang / 2, bang) : core + 3.2 * Math.sin(Math.PI * part(s.t, bang, bang + 0.25)), s.hot);
}

// --- veil: the ring loosens into three rippling curtains, like an aurora; holding draws them
// back into one.

function _veil(ctx, s) {
    const gap = _gap(s.t, 0.3), t = smooth(part(s.t, 0.22, 1)) * (1 - smooth(s.hold));
    _shrinkStem(ctx, smooth(part(s.t, 0, 0.45)));
    if (gap > 0) {
        _ring(ctx, RING, gap);
        return;
    }
    if (t > 0.15 || s.hold > 0)
        ctx.strokeStyle = s.hot;
    for (let i = 0; i < 3; i++) {
        const time = s.time * (i % 2 ? -1 : 1);
        // One bright strand each, and three fainter ones trailing it.
        for (let j = 0; j < 4; j++) {
            const lag = j * 0.28 * t;
            ctx.lineWidth = mix(1.75, j ? 0.8 : 1.5, t);
            ctx.globalAlpha = mix(1, j ? 0.55 - j * 0.1 : 1, t);
            _trace(ctx, 110, u => {
                const a = u * TAU, wave = 1.5 * Math.sin(3 * a + time * 1.1 + i + lag) + 1.2 * Math.sin(5 * a - time * 0.9 + i * 2 + lag * 2) + 0.6 * Math.sin(9 * a + time * 1.6 + lag * 3);
                return polar(mix(RING, 8 + i * 6.4 + j * 1.1, t) + t * wave, a);
            }, true);
        }
    }
}

// --- shatter: the symbol breaks into pieces that drift around a core, and is put back together.

function _shatter(ctx, s) {
    const out = 1 - Math.pow(1 - part(s.t, 0.16, 1), 3), pull = smooth(s.hold), spin = _turn(s.time * 0.3, TAU) * out;
    // The ring draws in for a moment before it breaks.
    const squeeze = 1 - 0.35 * Math.sin(Math.PI * part(s.t, 0, 0.3)), inRing = 30, inStem = 6;
    for (let i = 0; i < inRing + inStem; i++) {
        const stem = i >= inRing, u = stem ? (i - inRing + 0.5) / inStem : (i + 0.5) / inRing;
        const home = stem ? UP : UP + GAP + u * (TAU - 2 * GAP), away = stem ? UP + 1.2 * Math.sin(i * 5.3) : home;
        const drift = (15 + 11 * Math.abs(Math.sin(i * 12.9898))) * (1 - 0.62 * pull) + 0.9 * Math.sin(s.time * 1.8 + i * 2.1);
        const p = polar(mix((stem ? STEM_FROM + STEM * u : RING) * squeeze, drift, out), mix(home, away, out) + spin + out * 0.35 * Math.sin(i * 3.7));
        const d = polar((stem ? STEM / inStem : RING * (TAU - 2 * GAP) / inRing) / 2 * mix(1, 0.55, out), (stem ? UP : home + Math.PI / 2) + spin + out * 5 * Math.sin(i * 7.7));
        ctx.globalAlpha = mix(1, 0.5 + 0.5 * Math.abs(Math.sin(i * 4.1 + s.time)), out);
        ctx.strokeStyle = out > 0.3 ? s.hot : s.ink;
        segment(ctx, p[0] - d[0], p[1] - d[1], p[0] + d[0], p[1] + d[1]);
    }
    ctx.globalAlpha = 1;
    dot(ctx, 0, 0, (3.4 + 3 * pull) * part(s.t, 0.25, 0.5), s.hot);
}

// --- plexus: the pieces gather into stars that join up with their neighbours.

function _plexus(ctx, s) {
    const out = 1 - Math.pow(1 - part(s.t, 0.1, 1), 3), spread = 1 - 0.55 * smooth(s.hold), count = 18, near = 12.5;
    const stars = Array.from({ length: count }, (_, i) => {
        // The golden angle spreads them evenly over the disc.
        const p = polar((5 + 20 * Math.sqrt((i + 0.5) / count)) * spread, i * 2.39996);
        return [p[0] + 2.2 * Math.sin(s.time * 0.9 + i * 1.7), p[1] + 2.2 * Math.cos(s.time * 0.75 + i * 2.3)];
    });

    const joined = part(s.t, 0.55, 1);
    if (joined > 0) {
        ctx.save();
        ctx.strokeStyle = s.hot;
        ctx.lineWidth = 1;
        for (let i = 0; i < count; i++) {
            for (let j = 0; j < i; j++) {
                const d = Math.hypot(stars[i][0] - stars[j][0], stars[i][1] - stars[j][1]);
                if (d >= near)
                    continue;
                ctx.globalAlpha = joined * 0.9 * (1 - d / near) + 0.06;
                segment(ctx, stars[i][0], stars[i][1], stars[j][0], stars[j][1]);
            }
        }
        ctx.restore();
    }

    const inRing = 30, inStem = 6;
    if (out > 0.3)
        ctx.strokeStyle = s.hot;
    for (let i = 0; i < inRing + inStem; i++) {
        const stem = i >= inRing, u = stem ? (i - inRing + 0.5) / inStem : (i + 0.5) / inRing, a = UP + GAP + u * (TAU - 2 * GAP);
        const p = between(stem ? [0, -STEM_FROM - STEM * u] : polar(RING, a), stars[i % count], out);
        const d = polar(mix((stem ? STEM / inStem : RING * (TAU - 2 * GAP) / inRing) / 2, 0.05, out), stem ? UP : a + Math.PI / 2);
        segment(ctx, p[0] - d[0], p[1] - d[1], p[0] + d[0], p[1] + d[1]);
    }
    ctx.globalAlpha = part(s.t, 0.6, 1);
    stars.forEach((p, i) => dot(ctx, p[0], p[1], 1.1 + 1.1 * _hash(i + 3), s.hot));
}

function draw(ctx, name, s) {
    ctx.save();
    ctx.lineWidth = 1.75;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.strokeStyle = s.ink;
    if (s.t === 0) {
        _ring(ctx, RING, GAP);
        _shrinkStem(ctx, 0);
    } else {
        ({ liftoff: _liftoff, hotspot: _hotspot, wormhole: _wormhole, lens: _lens, remnant: _remnant, veil: _veil, shatter: _shatter, plexus: _plexus })[name](ctx, s);
    }
    ctx.restore();
}
