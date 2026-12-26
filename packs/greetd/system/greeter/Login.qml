pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd

// Talks to greetd: one PAM conversation per try, started when the password is sent.
Singleton {
    id: root

    // idle, checking, finger, wrong or ready
    property string phase: "idle"
    // What went wrong or what PAM asks for; empty when there is nothing to say.
    property string notice: ""
    property bool noticeBad: false

    readonly property var account: _accounts(passwd.text())[0] ?? null
    readonly property string user: account?.name ?? ""
    readonly property bool hasReader: pamFprintd.loaded
    readonly property bool waiting: _queued !== ""
    readonly property bool busy: phase === "checking" || phase === "finger"

    property string _password: ""
    property bool _answered: false
    // Sent while the last try was not over: PAM cannot be interrupted while it waits for a finger.
    property string _queued: ""

    function submit(password) {
        if (phase === "ready" || (password === "" && (busy || !hasReader)))
            return;
        if (busy || settle.running) {
            _queued = password;
            return;
        }
        if (!Greetd.available)
            return _refuse("greetd is not running");
        if (!account)
            return _refuse("No user to log in");
        _password = password;
        _answered = password !== "";
        notice = "";
        noticeBad = false;
        phase = "checking";
        Greetd.createSession(user);
    }

    function launch() {
        // A login shell, so the session gets the user's own environment. greetd joins the words with
        // spaces and gives the result to sh, so none of them may need quoting.
        Greetd.launch([account.shell, "-l", "-c", "start-hyprland"], ["XDG_SESSION_TYPE=wayland", "XDG_CURRENT_DESKTOP=Hyprland", "XDG_SESSION_DESKTOP=Hyprland", "DESKTOP_SESSION=hyprland"], true);
    }

    // Typing again after a refusal.
    function retry() {
        if (phase !== "wrong")
            return;
        notice = "";
        phase = "idle";
    }

    function _refuse(message) {
        _password = "";
        notice = message;
        noticeBad = true;
        phase = "wrong";
        settle.restart();
    }

    function _accounts(text) {
        return text.split("\n").map(l => l.split(":")).filter(f => f.length === 7 && f[2] >= 1000 && f[2] < 60000 && !/(nologin|false)$/.test(f[6])).map(f => ({ name: f[0], shell: f[6] || "/bin/sh" }));
    }

    // After a refusal Quickshell cancels the session, and would take greetd's reply to that for the
    // success of a new one started right away.
    Timer {
        id: settle
        interval: 300
        onRunningChanged: if (!running && root._queued !== "") {
            const next = root._queued;
            root._queued = "";
            root.submit(next);
        }
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired) {
            if (responseRequired) {
                Greetd.respond(root._password);
                root._password = "";
            } else if (!error && /finger/i.test(message)) {
                root.noticeBad = root._answered;
                root.notice = root._answered ? "Wrong password. Try again or touch the fingerprint reader" : "Touch the fingerprint reader";
                root.phase = "finger";
            } else {
                root.notice = message;
                root.noticeBad = error;
            }
        }
        function onAuthFailure() {
            // PAM's own reason, such as a locked account, says more than ours.
            const reason = root.phase === "checking" && root.notice !== "" ? root.notice : root._answered ? "Wrong password" : "Fingerprint not recognised";
            root._refuse(reason);
        }
        function onError(error) {
            root._refuse(error);
        }
        function onReadyToLaunch() {
            root._queued = "";
            root.notice = "";
            root.phase = "ready";
        }
    }

    FileView {
        id: passwd
        path: "/etc/passwd"
        blockLoading: true
    }
    FileView {
        id: pamFprintd
        path: "/usr/lib/security/pam_fprintd.so"
        blockLoading: true
        printErrors: false
    }
}
