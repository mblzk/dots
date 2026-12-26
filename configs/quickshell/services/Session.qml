pragma Singleton

import Quickshell
import Quickshell.Hyprland

// What a power menu can do. Asking first, for what ends the session, is up to the menu.
Singleton {
    function lock() {
        Quickshell.execDetached(["sh", "-c", "swaylock -C ~/.config/swaylock/swaylock.conf"]);
    }

    function suspend() {
        Quickshell.execDetached(["systemctl", "suspend"]);
    }

    function logOut() {
        Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.exit()" : "exit");
    }

    function reboot() {
        Quickshell.execDetached(["systemctl", "reboot"]);
    }

    function powerOff() {
        Quickshell.execDetached(["systemctl", "poweroff"]);
    }
}
