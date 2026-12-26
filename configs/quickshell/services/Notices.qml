pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs

// The session's notification server. A notice is on screen (`live`), waiting out a pause
// (`held`), or in the list behind the bell (`past`).
Singleton {
    id: root

    readonly property alias paused: kept.paused
    readonly property int waiting: held.length
    // Oldest first.
    property var live: []
    property var held: []
    // Newest first.
    property var past: []
    // Where the notices are; it stays put while any are showing.
    property string screen: ""

    readonly property int maxLive: 8
    readonly property int maxPast: 20
    // Characters kept of a text; stripping markup from a very long one would block the shell.
    readonly property int maxText: 4000
    // How long NoticeStack takes to close one.
    readonly property int leaveTime: 280

    component Notice: Scope {
        id: notice

        // Null once closed on the bus; what is needed for display is copied.
        property Notification source
        property string app
        property string summary
        property string body
        property string picture
        property bool critical
        property var actions: []
        property bool canOpen
        property bool canReply
        // The `value` hint, a percentage; -1 without one.
        property int value: -1
        // Milliseconds on screen; 0 stays until dismissed.
        property int duration
        property real time: Date.now()
        property int count: 1
        // Its place in the stack when it came, so its star keeps still as others leave.
        property int slot: 0
        // Share of `duration` used up.
        property real spent: 0
        property bool pointedAt: false
        property bool closing: false
        // Closed by its app while pointed at or being answered; it goes once that ends.
        property bool withdrawn: false

        signal repeated

        onPointedAtChanged: if (withdrawn && !pointedAt)
            closing = true

        function read() {
            const n = source;
            app = n.appName;
            summary = root._plain(n.summary);
            body = root._plain(n.body);
            critical = n.urgency === NotificationUrgency.Critical;
            actions = n.actions.filter(a => a.identifier !== "default").map(a => ({
                        id: a.identifier,
                        text: a.text
                    }));
            canOpen = n.actions.some(a => a.identifier === "default");
            canReply = n.hasInlineReply;
            const v = Number(n.hints.value ?? -1);
            value = v >= 0 && v <= 100 ? Math.round(v) : -1;
            // Files and pixel data only: a named icon says nothing the text does not.
            picture = n.image.startsWith("image://icon//") ? "file://" + encodeURI(n.image.slice(13)).replace(/[#?]/g, encodeURIComponent) : n.image.startsWith("image://icon/") ? "" : n.image;
            duration = n.expireTimeout >= 0 ? n.expireTimeout : critical ? 0 : n.urgency === NotificationUrgency.Low ? 3000 : 10000;
        }

        // Its own function, as Qt.callLater merges calls to a shared one, whatever the arguments.
        function update() {
            root._updated(notice);
        }

        function forget() {
            source = null;
            actions = [];
            canOpen = false;
            canReply = false;
        }

        readonly property Timer leaving: Timer {
            interval: root.leaveTime
            running: notice.closing
            onTriggered: root._stow(notice)
        }

        // An app updating a notice in place changes several properties at once, without a new
        // notification signal.
        readonly property Connections updates: Connections {
            target: notice.source
            function onSummaryChanged() {
                Qt.callLater(notice.update);
            }
            function onBodyChanged() {
                Qt.callLater(notice.update);
            }
            function onHintsChanged() {
                Qt.callLater(notice.update);
            }
            function onActionsChanged() {
                Qt.callLater(notice.update);
            }
            function onClosed(reason) {
                notice.forget();
                if (reason === NotificationCloseReason.CloseRequested)
                    root._withdraw(notice);
            }
        }
    }

    // Survives a config reload; the notices still open on the bus come back by themselves.
    PersistentProperties {
        id: kept
        reloadableId: "notices"
        property bool paused: false
        // Bus ids of the notices held, to tell them from those already in the list.
        property string heldIds: ""
    }

    NotificationServer {
        actionsSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        inlineReplySupported: true
        persistenceSupported: true

        onNotification: n => {
            n.tracked = true;
            const notice = maker.createObject(root, { source: n });
            notice.read();
            const wasHeld = kept.paused && kept.heldIds.split(" ").includes(String(n.id));
            if (n.lastGeneration && !notice.critical && !wasHeld)
                root._remember(notice);
            else
                root._add(notice);
        }
    }

    Component {
        id: maker
        Notice {}
    }

    // One clock for all, so several notices still mean one repaint per tick. A tick moves the
    // ring by about a pixel.
    Timer {
        readonly property var ticking: root.live.filter(n => n.duration > 0 && !n.pointedAt && !n.closing)
        interval: 100
        repeat: true
        running: ticking.length > 0
        onTriggered: ticking.forEach(n => {
            n.spent = Math.min(1, n.spent + interval / n.duration);
            if (n.spent === 1)
                root.close(n);
        })
    }

    function togglePause() {
        kept.paused = !kept.paused;
        if (kept.paused)
            return;
        const waiting = held;
        held = [];
        kept.heldIds = "";
        waiting.forEach(_add);
    }

    // Takes a notice off the screen and into the list.
    function close(notice) {
        notice.closing = true;
    }

    function dismiss(notice) {
        const source = notice.source;
        notice.forget();
        source?.dismiss();
        notice.closing = true;
    }

    // What a click does: the app's own default action, or nothing beyond putting it away.
    function open(notice) {
        if (notice.canOpen)
            act(notice, "default");
        else
            dismiss(notice);
    }

    function act(notice, id) {
        raise.restart();
        notice.source?.actions.find(a => a.identifier === id)?.invoke();
        if (past.includes(notice))
            remove(notice);
        else
            notice.closing = true;
    }

    function reply(notice, text) {
        notice.source?.sendInlineReply(text);
        notice.closing = true;
    }

    function showAgain(notice) {
        if (live.includes(notice))
            return;
        past = past.filter(n => n !== notice);
        _show(notice);
    }

    function remove(notice) {
        live = live.filter(n => n !== notice);
        past = past.filter(n => n !== notice);
        _discard(notice);
    }

    function clear() {
        const old = past;
        past = [];
        old.forEach(_discard);
    }

    function _add(notice) {
        if (kept.paused) {
            held = held.concat(notice);
            kept.heldIds += ` ${notice.source?.id}`;
            return;
        }
        // The open list is where it would go anyway.
        if (Popups.open === "notices" && !notice.critical) {
            _remember(notice);
            return;
        }
        _show(notice);
    }

    function _show(notice) {
        const twin = live.find(n => !n.closing && n.app === notice.app && n.summary === notice.summary && n.body === notice.body);
        if (twin) {
            if (notice.source) {
                const old = twin.source;
                twin.source = notice.source;
                twin.withdrawn = false;
                twin.read();
                old?.dismiss();
            }
            twin.count++;
            twin.time = notice.time;
            twin.spent = 0;
            twin.repeated();
            notice.source = null;
            notice.destroy();
            return;
        }
        if (live.length === 0 || _screenGone())
            _pickScreen();
        notice.closing = false;
        notice.spent = 0;
        notice.slot = live.length > 0 ? Math.max(...live.map(n => n.slot)) + 1 : 0;
        live = live.concat(notice);
        _makeRoom(notice);
    }

    function _makeRoom(notice) {
        const open = live.filter(n => !n.closing);
        open.filter(n => n !== notice && !n.critical && !n.pointedAt).slice(0, Math.max(0, open.length - maxLive)).forEach(close);
    }

    function _screenGone() {
        return !Quickshell.screens.some(s => s.name === screen);
    }

    // The focused monitor may still be the one just unplugged.
    function _pickScreen() {
        const names = Quickshell.screens.map(s => s.name), focused = Hyprland.focusedMonitor?.name;
        screen = names.includes(focused) ? focused : names[0] ?? "";
    }

    function _withdraw(notice) {
        if (held.includes(notice)) {
            held = held.filter(n => n !== notice);
            _remember(notice);
        } else if (live.includes(notice)) {
            notice.withdrawn = true;
            if (!notice.pointedAt)
                notice.closing = true;
        }
    }

    function _updated(notice) {
        if (!notice?.source)
            return;
        notice.read();
        if (past.includes(notice)) {
            notice.time = Date.now();
            notice.count = 1;
            // Left where it is in the open list, so nothing moves under the pointer.
            if (Popups.open === "notices" && !notice.critical)
                return;
            past = past.filter(n => n !== notice);
            _add(notice);
        } else {
            notice.spent = 0;
            if (notice.closing && (Popups.open !== "notices" || notice.critical)) {
                notice.closing = false;
                _makeRoom(notice);
            }
        }
    }

    function _stow(notice) {
        live = live.filter(n => n !== notice);
        _remember(notice);
    }

    function _remember(notice) {
        // While the list is open an app's updates belong in the entry, not in a new one each.
        if (Popups.open !== "notices")
            _release(notice);
        notice.closing = false;
        notice.withdrawn = false;
        notice.pointedAt = false;
        const all = [notice].concat(past);
        past = all.slice(0, maxPast);
        all.slice(maxPast).forEach(_discard);
    }

    // Kept open only for its actions. An app that sends the same notice under the same id again
    // would otherwise go unseen, as nothing about it changes.
    function _release(notice) {
        if (notice.canOpen || notice.canReply || notice.actions.length > 0)
            return;
        const source = notice.source;
        notice.forget();
        source?.expire();
    }

    function _discard(notice) {
        const source = notice.source;
        notice.source = null;
        source?.dismiss();
        notice.destroy();
    }

    // Bodies may carry the notification spec's markup.
    function _plain(s) {
        const names = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'" };
        return s.slice(0, maxText).replace(/<br\s*\/?>/gi, "\n").replace(/<\/?(b|i|u|a|img)\b[^>]*>/gi, "").replace(/&(?:#(\d+|x[\da-f]+)|(amp|lt|gt|quot|apos));/gi, (m, code, name) => {
            if (name)
                return names[name] ?? m;
            const n = Number(code.replace(/^x/i, "0x"));
            return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : m;
        }).trim();
    }

    Connections {
        target: Popups
        function onOpenChanged() {
            if (Popups.open === "notices")
                root.live.filter(n => !n.critical).forEach(root.close);
            else
                root.past.forEach(root._release);
        }
    }

    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root._screenGone())
                root._pickScreen();
        }
    }

    // Quickshell cannot hand the app an activation token, so an app that tries to raise its
    // window only gets it marked urgent. Right after a click, that means: go there.
    Timer {
        id: raise
        interval: 1500
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "urgent" || !raise.running || !/^[0-9a-f]+$/.test(event.data))
                return;
            raise.stop();
            const address = `address:0x${event.data}`;
            Hyprland.dispatch(Hyprland.usingLua ? `hl.dsp.focus({ window = "${address}" })` : `focuswindow ${address}`);
        }
    }
}
