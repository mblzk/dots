pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// What a launcher can start: applications and their extra actions, shell commands, and symbols to
// copy. Remembers how often each application is started, so the usual ones come first.
Singleton {
    id: root

    readonly property int maxResults: 7
    readonly property int maxMostUsed: 5
    readonly property string terminal: "kitty"
    readonly property var applications: DesktopEntries.applications.values.filter(e => !e.noDisplay)
    // By desktop entry: { count, time }, the count halving every 30 days.
    property var used: ({})
    property var _symbols: []

    // Results are { key, kind, name, hit }, `hit` being the positions of the letters that match.
    function search(text) {
        const query = text.trim().toLowerCase();
        if (query === "")
            return applications.filter(e => used[e.id]).sort((a, b) => _weight(b.id) - _weight(a.id)).slice(0, maxMostUsed).map(e => _application(e, []));
        if (query.startsWith(":sh"))
            return query === ":sh" ? [] : [_command(text.trim().slice(3).trim())];

        const found = [];
        for (const entry of applications) {
            const usual = Math.min(28, 4 * _weight(entry.id)), match = _match(query, entry.name);
            if (match)
                found.push({ score: match.score + usual, item: _application(entry, match.hit) });
            else if (query.length > 1 && [entry.genericName, ...entry.keywords].some(t => _match(query, t)?.score >= 80))
                found.push({ score: 20 + usual / 2, item: _application(entry, []) });
        }
        const apps = found.sort((a, b) => b.score - a.score || a.item.name.localeCompare(b.item.name)).map(f => f.item).slice(0, maxResults);
        const symbols = _findSymbols(query).slice(0, Math.min(apps.length > 0 ? 3 : maxResults, maxResults - apps.length));
        const all = apps.concat(symbols);
        return all.length > 0 ? all : [_command(text.trim())];
    }

    // What else an application offers besides starting it.
    function actions(item) {
        if (item?.kind !== "application")
            return [];
        const window = _window(item.entry), offered = item.entry.actions.map(a => ({ key: a.id, kind: "action", name: a.name, action: a, entry: item.entry }));
        return window ? [{ key: "", kind: "window", name: "Go to window", window: window }, ...offered] : offered;
    }

    function run(item) {
        switch (item.kind) {
        case "application":
            _remember(item.entry.id);
            return start(item.entry.runInTerminal ? [terminal, ...item.entry.command] : item.entry.command, item.entry.workingDirectory);
        case "action":
            _remember(item.entry.id);
            return start(item.action.command, item.entry.workingDirectory);
        case "window":
            return _focus(`address:0x${item.window.address}`);
        case "symbol":
            return start(["wl-copy", "--", item.symbol]);
        case "command":
            return start([Quickshell.env("SHELL") || "sh", "-c", item.command]);
        }
    }

    // Through Hyprland: a child of this service would be killed whenever the shell restarts.
    function start(command, directory) {
        const quote = s => "'" + s.replace(/[\x00-\x1f\x7f]/g, " ").replace(/'/g, "'\\''") + "'";
        const line = (directory ? `cd ${quote(directory)} && ` : "") + "exec " + command.map(quote).join(" ");
        Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.exec_cmd(${JSON.stringify(line)})` : `exec ${line}`);
    }

    function _focus(address) {
        Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.focus({ window = "${address}" })` : `focuswindow ${address}`);
    }

    function _application(entry, hit) {
        return { key: "application:" + entry.id, kind: "application", name: entry.name, hit: hit, entry: entry };
    }

    function _command(command) {
        return { key: "command", kind: "command", name: "$ " + command, hit: [], command: command };
    }

    // The engine's regular expressions have no Unicode classes; only letters have two cases.
    function _inWord(c) {
        return c.toLowerCase() !== c.toUpperCase() || (c >= "0" && c <= "9");
    }

    // Best at the start of the text, then at the start of a word, then inside one, then letters
    // scattered in order from the start of a word.
    function _match(query, text) {
        const name = text.toLowerCase(), at = name.indexOf(query), starts = i => i === 0 || !_inWord(name[i - 1]);
        const from = [...query].map((_, i) => i);
        if (at >= 0) {
            const words = [];
            for (let i = at; i >= 0; i = name.indexOf(query, i + 1))
                words.push(i);
            const best = words.find(starts) ?? at;
            return { score: best === 0 ? 100 : starts(best) ? 80 : 50, hit: from.map(i => i + best) };
        }
        const hit = [];
        let next = 0;
        for (const c of query) {
            const i = name.indexOf(c, next);
            if (i < 0)
                return null;
            hit.push(i);
            next = i + 1;
        }
        return starts(hit[0]) ? { score: 30 - Math.min(29, hit[hit.length - 1] - hit[0] - hit.length + 1), hit: hit } : null;
    }

    // Every word typed has to begin a word of the name; a short one has to be that word. Names that
    // have it whole come first, then the shortest.
    function _findSymbols(query) {
        if (query.length < 2)
            return [];
        const words = query.split(/\s+/).map(w => w.length < 3 ? ` ${w} ` : ` ${w}`), whole = ` ${query} `;
        return _symbols.filter(s => words.every(w => s.words.includes(w))).sort((a, b) => b.words.includes(whole) - a.words.includes(whole) || a.name.length - b.name.length || a.order - b.order).map(s => {
            const at = s.words.indexOf(words[0]);
            return { key: "symbol:" + s.symbol, kind: "symbol", name: `${s.symbol} ${s.name}`, symbol: s.symbol, hit: [...words[0].trim()].map((_, i) => s.symbol.length + 1 + at + i) };
        });
    }

    function _window(entry) {
        const own = [entry.startupClass, entry.id, entry.id.split(".").pop()].filter(n => n).map(n => n.toLowerCase());
        const windows = Hyprland.toplevels.values.filter(t => own.includes((t.wayland?.appId || t.lastIpcObject?.class || "").toLowerCase()));
        return windows.sort((a, b) => (a.lastIpcObject?.focusHistoryID ?? 99) - (b.lastIpcObject?.focusHistoryID ?? 99))[0] ?? null;
    }

    function _weight(id) {
        const u = used[id];
        return u ? u.count * Math.pow(0.5, (Date.now() - u.time) / (30 * 864e5)) : 0;
    }

    function _remember(id) {
        used = Object.assign({}, used, { [id]: { count: _weight(id) + 1, time: Date.now() } });
        store.setText(JSON.stringify(used));
    }

    // Not Quickshell.statePath, which is separate for every shell: what is used is the same in all styles.
    FileView {
        id: store
        path: `${Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state"}/quickshell/apps.json`
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                const valid = {};
                for (const id in saved)
                    if (saved[id]?.count > 0 && saved[id]?.time > 0)
                        valid[id] = saved[id];
                root.used = valid;
            } catch (e) {
                console.warn("apps.json is unreadable, starting over:", e);
            }
        }
    }

    // Generated from the Unicode character names: symbol, tab, name.
    FileView {
        path: Qt.resolvedUrl("symbols.tsv")
        onLoaded: root._symbols = text().trim().split("\n").map((l, i) => {
            const [symbol, name] = l.split("\t");
            return { order: i, symbol: symbol, name: name, words: ` ${name.replace(/-/g, " ")} ` };
        })
    }
}
