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
    // { key, ident, message, full, priority, count, last (ms), unit, pid, crash: { exe, signal } | null }
    property var entries: []
    // [{ unit, user }]
    property var failed: []
    // { when (ms), upgraded, installed, restart: [{ comm, count }], kernel, kernelPending } | null
    property var upgrade: null
    property var muted: []
    property real readAt: 0

    readonly property var crashes: entries.filter(e => e.crash !== null)
    readonly property int crashCount: crashes.reduce((n, e) => n + e.count, 0)

    function mute(ident) {
        muted = muted.includes(ident) ? muted.filter(m => m !== ident) : muted.concat([ident]);
        _save();
    }

    function markRead() {
        readAt = Date.now();
        _save();
    }

    function openInTerminal(e) {
        if (!e)
            Caps.inTerminal(["journalctl", "-b", "-e"]);
        else if (e.crash)
            Caps.inTerminal(["coredumpctl", "info", String(e.pid)]);
        else if (e.unit !== "" && !e.unit.endsWith(".scope"))
            Caps.inTerminal(["journalctl", "-e", e.userUnit ? "--user-unit" : "-u", e.unit]);
        else
            Caps.inTerminal(["journalctl", "-e", "-t", e.ident]);
    }

    function _scopeArgs() {
        return scope === "prev" ? ["-b", "-1"] : scope === "7d" ? ["--since=-7d"] : ["-b", "0"];
    }

    function refresh() {
        if (!active)
            return;
        query.running = false;
        query.running = true;
        follow.running = false;
        follow.running = scope === "boot";
        units.running = true;
        if (Caps.pkgLog !== "")
            upgrades.running = true;
    }

    function _decode(m) {
        // Non-UTF-8 messages come through as byte arrays.
        return typeof m === "string" ? m : Array.isArray(m) ? String.fromCharCode(...m.filter(b => b < 128)) : "";
    }

    function _ingest(lines, replace) {
        const byKey = {};
        if (!replace)
            for (const e of entries)
                byKey[e.key] = Object.assign({}, e);
        for (const line of lines) {
            if (line === "")
                continue;
            let j;
            try {
                j = JSON.parse(line);
            } catch (err) {
                continue;
            }
            const full = _decode(j.MESSAGE).trim();
            const ident = j.SYSLOG_IDENTIFIER || j._COMM || "?";
            const crash = j.COREDUMP_EXE || /dumped core/.test(full) ? {
                exe: j.COREDUMP_COMM || (full.match(/\(([^)]+)\) of user/) ?? [, "?"])[1],
                signal: j.COREDUMP_SIGNAL_NAME || ""
            } : null;
            const shown = crash ? crash.exe : ident;
            const message = full.split("\n")[0];
            const key = shown + "\u0000" + (crash ? "crash" : message.replace(/\d+/g, "#"));
            const t = Number(j.__REALTIME_TIMESTAMP) / 1000;
            const g = byKey[key] ?? (byKey[key] = {
                    key: key,
                    ident: shown,
                    message: crash ? ("core dumped" + (crash.signal ? " · " + crash.signal : "")) : message,
                    full: full,
                    priority: Number(j.PRIORITY),
                    count: 0,
                    last: 0,
                    unit: j._SYSTEMD_USER_UNIT || j._SYSTEMD_UNIT || "",
                    userUnit: !!j._SYSTEMD_USER_UNIT,
                    pid: j._PID || "",
                    crash: crash
                });
            g.count++;
            if (t >= g.last) {
                g.last = t;
                g.full = full;
                g.pid = j._PID || g.pid;
            }
            g.priority = Math.min(g.priority, Number(j.PRIORITY));
        }
        entries = Object.values(byKey).sort((a, b) => b.last - a.last);
    }

    function _save() {
        store.setText(JSON.stringify({
            muted: muted,
            readAt: readAt
        }));
    }

    onActiveChanged: active ? refresh() : (follow.running = false)
    onScopeChanged: refresh()
    onLevelChanged: refresh()

    Process {
        id: query
        command: ["journalctl", "-o", "json", "-q", "--no-pager", "-n", "500", "-p", root.level === "warn" ? "warning" : "err"].concat(root._scopeArgs())
        stdout: StdioCollector {
            onStreamFinished: root._ingest(text.split("\n"), true)
        }
    }

    Process {
        id: follow
        command: ["journalctl", "-f", "-o", "json", "-q", "-n", "0", "-p", root.level === "warn" ? "warning" : "err"]
        stdout: SplitParser {
            onRead: line => root._ingest([line], false)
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
