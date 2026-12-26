#!/bin/sh
# greetd's greeter: the Quickshell login screen in cage, or a text login if that cannot run.

# The console's keyboard settings, kept by `localectl set-x11-keymap`; cage defaults to US.
[ -r /etc/vconsole.conf ] && . /etc/vconsole.conf
export XKB_DEFAULT_LAYOUT="${XKBLAYOUT:-}" XKB_DEFAULT_MODEL="${XKBMODEL:-}"
export XKB_DEFAULT_VARIANT="${XKBVARIANT:-}" XKB_DEFAULT_OPTIONS="${XKBOPTIONS:-}"

export QT_QPA_PLATFORM=wayland QT_WAYLAND_DISABLE_WINDOWDECORATION=1
# The greeter user has no home directory to keep caches in.
export HOME="${XDG_RUNTIME_DIR:-/tmp}"

# -s: Ctrl+Alt+F3 still reaches a console.
systemd-cat -t greeter cage -s -d -m last -- qs -p /usr/local/share/greeter && exit
exec agreety --cmd start-hyprland
