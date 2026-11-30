pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Errors (and optionally warnings) from the journal, grouped by source and message, plus
// failed units and the last upgrade. Everything runs only while `active` (the observatory
// is visible): one catch-up query on show, then an idle `journalctl -f` for this boot.
Singleton {
    id: root

    property bool active: false
    property string scope: "boot"   // boot | prev | 7d
    property string level: "err"    // err | warn
    // Grouped entries, newest first:
    // { key, ident, byComm, message, full, priority, count, last (ms), unit, userUnit, pid, crash: { exe, signal } | null }
    property var entries: []
    // [{ unit, user }]
    property var failed: []
    // { when (ms), upgraded, installed, restart: [{ comm, count }], kernel, kernelPending } | null
    property var upgrade: null
    property var muted: []
    property real readAt: 0
    readonly property int maxGroups: 200
    readonly property int slowInterval: 5 * 60 * 1000

    readonly property var crashes: entries.filter(e => e.crash !== null)
    readonly property int crashCount: crashes.reduce((n, e) => n + e.count, 0)

    property real _lastSlow: 0
    property var _pending: []

    function mute(ident) {
        muted = muted.includes(ident) ? muted.filter(m => m !== ident) : muted.concat([ident]);
        _save();
    }

    function markRead() {
        readAt = Date.now();
        _save();
    }

    function openInTerminal(e) {
        const filter = ["-e", "-p", _priority()].concat(_scopeArgs());
        if (!e)
            Caps.inTerminal(["journalctl"].concat(filter));
        else if (e.crash)
            Caps.inTerminal(["coredumpctl", "info", String(e.pid)]);
        else if (e.unit !== "" && !e.unit.endsWith(".scope"))
            Caps.inTerminal(["journalctl"].concat(filter, [e.userUnit ? "--user-unit" : "-u", e.unit]));
        else
            Caps.inTerminal(["journalctl"].concat(filter, e.byComm ? ["_COMM=" + e.ident] : ["-t", e.ident]));
    }

    function _priority() {
        return level === "warn" ? "warning" : "err";
    }

    function _scopeArgs() {
        return scope === "prev" ? ["-b", "-1"] : scope === "7d" ? ["--since=-7d"] : ["-b", "0"];
    }

    // Commands are assigned here rather than bound, so a tab change can't run the previous
    // tab's query (change handlers fire before dependent bindings re-evaluate).
    function refresh() {
        if (!active)
            return;
        _pending = [];
        query.running = false;
        query.command = ["journalctl", "-o", "json", "-q", "--no-pager", "-n", "500", "-p", _priority()].concat(_scopeArgs());
        query.running = true;
        follow.running = false;
        follow.command = ["journalctl", "-f", "-o", "json", "-q", "-n", "0", "-p", _priority()];
        follow.running = scope === "boot";
        // Failed units and the upgrade scan change rarely; refresh them at most every few minutes.
        if (Caps.ready && Date.now() - _lastSlow > slowInterval) {
            _lastSlow = Date.now();
            units.running = true;
            if (Caps.pkgLog !== "")
                upgrades.running = true;
        }
    }

    function _text(m) {
        // Non-UTF-8 messages arrive as byte arrays, repeated fields as arrays of strings.
        const s = typeof m === "string" ? m : !Array.isArray(m) ? "" : m.every(x => typeof x === "number") ? String.fromCharCode(...m.slice(0, 4096).filter(b => b < 128)) : m.filter(x => typeof x === "string").join(" ");
        return s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "").replace(/[\x00-\x08\x0b-\x1f\x7f]/g, "");
    }

    function _ingest(lines, replace) {
        const byKey = {};
        if (!replace)
            for (const e of entries)
                byKey[e.key] = Object.assign({}, e);
        for (const line of lines) {
            if (line === "")
                continue;
            try {
                const j = JSON.parse(line);
                const full = _text(j.MESSAGE).trim();
                const byComm = !j.SYSLOG_IDENTIFIER;
                const ident = _text(j.SYSLOG_IDENTIFIER || j._COMM) || "?";
                const crash = j.COREDUMP_EXE || /dumped core/.test(full) ? {
                    exe: _text(j.COREDUMP_COMM) || (full.match(/\(([^)]+)\) of user/) ?? [, "?"])[1],
                    signal: _text(j.COREDUMP_SIGNAL_NAME)
                } : null;
                const shown = crash ? crash.exe : ident;
                const message = full.split("\n")[0];
                // Numbers, hex and UUIDs vary between otherwise identical messages.
                const shape = message.replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, "U").replace(/\b(0x)?[0-9a-f]*\d[0-9a-f]*\b/gi, "#");
                const key = shown + "\u0000" + (crash ? "crash" : shape);
                // A crash's _PID/_SYSTEMD_UNIT belong to the systemd-coredump helper, not the crashed process.
                const pid = crash ? (j.COREDUMP_PID || j._PID || "") : (j._PID || "");
                const unit = crash ? _text(j.COREDUMP_USER_UNIT || j.COREDUMP_UNIT) : _text(j._SYSTEMD_USER_UNIT || j._SYSTEMD_UNIT);
                const t = Number(j.__REALTIME_TIMESTAMP) / 1000;
                const g = byKey[key] ?? (byKey[key] = {
                        key: key,
                        ident: shown,
                        byComm: !crash && byComm,
                        message: crash ? ("core dumped" + (crash.signal ? " · " + crash.signal : "")) : message,
                        full: full,
                        priority: Number(j.PRIORITY),
                        count: 0,
                        last: 0,
                        unit: unit,
                        userUnit: crash ? !!j.COREDUMP_USER_UNIT : !!j._SYSTEMD_USER_UNIT,
                        pid: pid,
                        crash: crash
                    });
                g.count++;
                if (t >= g.last) {
                    g.last = t;
                    g.full = full;
                    g.pid = pid || g.pid;
                }
                g.priority = Math.min(g.priority, Number(j.PRIORITY));
            } catch (err) {
                continue;
            }
        }
        entries = Object.values(byKey).sort((a, b) => b.last - a.last).slice(0, maxGroups);
    }

    function _save() {
        store.setText(JSON.stringify({
            muted: muted,
            readAt: readAt
        }));
    }

    // Debounced: passing through an empty workspace on the way to opening an app shouldn't
    // start a round of queries.
    onActiveChanged: {
        if (active)
            settle.restart();
        else {
            settle.stop();
            follow.running = false;
        }
    }
    onScopeChanged: refresh()
    onLevelChanged: refresh()

    Timer {
        id: settle
        interval: 1000
        onTriggered: root.refresh()
    }

    Process {
        id: query
        stdout: StdioCollector {
            onStreamFinished: root._ingest(text.split("\n"), true)
        }
    }

    // Live lines are folded in batches, so a log burst costs one regroup per half second.
    Process {
        id: follow
        stdout: SplitParser {
            onRead: line => {
                root._pending.push(line);
                if (!flush.running)
                    flush.start();
            }
        }
    }

    Timer {
        id: flush
        interval: 500
        onTriggered: {
            const batch = root._pending;
            root._pending = [];
            root._ingest(batch, false);
        }
    }

    Process {
        id: units
        command: ["sh", "-c", "systemctl --failed -o json --no-pager; echo; systemctl --user --failed -o json --no-pager"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                text.split("\n").filter(l => l.trim().startsWith("[")).forEach((l, i) => {
                    try {
                        for (const u of JSON.parse(l))
                            out.push({
                                unit: u.unit,
                                user: i === 1
                            });
                    } catch (err) {}
                });
                root.failed = out;
            }
        }
    }

    Process {
        id: upgrades
        command: ["sh", Quickshell.shellDir + "/scripts/upgrade-info.sh", Caps.pkgLog, Caps.pkgManager]
        stdout: StdioCollector {
            onStreamFinished: {
                const u = {
                    when: 0,
                    upgraded: 0,
                    installed: 0,
                    restart: [],
                    kernel: "",
                    kernelPending: false
                };
                for (const l of text.split("\n")) {
                    const f = l.split("|");
                    if (f[0] === "when") {
                        u.when = Number(f[1]) * 1000;
                        u.upgraded = Number(f[2]);
                        u.installed = Number(f[3]);
                    } else if (f[0] === "restart")
                        u.restart.push({
                            comm: f[1],
                            count: Number(f[2])
                        });
                    else if (f[0] === "kernel") {
                        u.kernel = f[1];
                        u.kernelPending = f[2] === "1";
                    }
                }
                root.upgrade = u.when > 0 || u.kernel !== "" ? u : null;
            }
        }
    }

    FileView {
        id: store
        path: Quickshell.statePath("journal.json")
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.muted = s.muted ?? [];
                root.readAt = s.readAt ?? 0;
            } catch (err) {}
        }
    }
}
