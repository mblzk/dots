# quickshell

## What & why
The Quickshell bar, dropdown panels, notifications, observatory (the desktop shown on empty
workspaces), device manager and the session's polkit agent, all in `configs/quickshell`. It runs as a
systemd user service so a crash restarts it. That matters because the same process is the
polkit agent: with no agent running, pkexec and other polkit requests are refused.

Notifications stack up in the upper right corner (`popups/NoticeStack.qml`), each with a ring
that empties as its time runs out; critical ones stay. Pointing at one opens it in full and
stops its clock, a click does what the app offers (usually going to its window), a right-click
dismisses it. The bell lists past ones, which can still be opened while the app waits for an
answer; right-clicking the bell pauses new ones. The list starts empty after a restart.

Volume and brightness keys draw their level along the bar's lower edge
(`qs ipc call bar level NAME PERCENT`) instead of sending a notification.

The power button sits on the desktop, under any windows; Super+M (`qs ipc call bar power`)
opens its menu over them. Log out, reboot and shut down have to be held. Each opening turns
the button into another of the shapes in `configs/quickshell/shapes.js`; drop one from
`names` to retire it.

Hardware is discovered at startup (`configs/quickshell/scripts/caps.sh`), so batteries,
radios, interfaces and the root helpers only show up in the UI when they exist.

## System changes
- Packages: `quickshell`, `ttf-ibm-plex`, `ttf-nerd-fonts-symbols-mono` (icons) and `upower`
  (battery) (pacman).
- Links: `~/.config/quickshell` -> `configs/quickshell`, and
  `~/.config/systemd/user/quickshell.service` -> `configs/systemd-user/quickshell.service`
  (enabled as a user unit; Hyprland starts it).
- Link `~/.local/share/dbus-1/services/org.freedesktop.Notifications.service` ->
  `configs/dbus/...`: a notification sent before the bar is up starts the bar, not dunst.
- Root helpers, copied root-owned (never linked) to `/usr/local/libexec`:
  - `qs-devctl`: device power control for the device manager. Runs through pkexec,
    polkit action `org.dotfiles.qs.devctl`, which needs an admin password (cached briefly).
    Reads one command per line; refuses devices backing a mounted filesystem or swap,
    GPUs driving a display and PCI bridges; ends after 5 idle minutes or when the window
    closes.
  - `qs-charge-limit` (only on batteries with charge thresholds): sets the charge limit.
    Action `org.dotfiles.qs.charge-limit` is allowed without a password for the active
    local session; it can only write an end threshold of 50–100 on a real battery.
- `/usr/share/polkit-1/actions/org.dotfiles.qs.policy`: the two actions above, each tied to
  its helper's path.
- `/etc/systemd/system/qs-charge-limit.service` (battery machines only, enabled):
  re-applies the saved limit from `/etc/qs-charge-limit.conf` at boot, for firmware that
  forgets it.
- Group `systemd-journal` for the user, so the observatory's journal panel can read
  system and kernel logs (read-only). Takes effect after logging in again.
- Hides KDE's polkit agent autostart (`~/.config/autostart/...desktop`, `Hidden=true`).

## Manual steps
1. `./dots apply` (one sudo prompt).
2. Log out and back in. Hyprland then starts the user service, Quickshell registers as
   the polkit agent, and the journal group applies.

## Polkit agent
Only one polkit agent can serve a session. `configs/hypr/hyprland.lua` no longer starts
`polkit-kde-authentication-agent-1`; if another agent is still running, Quickshell's
registration fails (logged as "An authentication agent already exists") until the next
login. The prompt shows the account polkit asks for, which is root when the user is not
in an admin group. Escape or CANCEL refuses the request.

## Coming from dunst
`./dots uninstall dunst` removes the old `~/.config/dunst` link; the package can go with
`sudo pacman -Rns dunst`.

## Troubleshooting
- Notifications still look like dunst: only one program can show them, and dunst got there
  first. `systemctl --user stop dunst` hands over at once.
- Bar missing after login: `systemctl --user status quickshell`. If it crashed repeatedly
  at start it hits the start limit; fix the error shown by
  `journalctl --user -u quickshell`, then `systemctl --user reset-failed quickshell` and
  `systemctl --user start quickshell`.
- Restart after editing the config through git (a branch switch or merge can make the
  live reload fail halfway): `systemctl --user restart quickshell`.
- Charge limit or DEVICES missing in the power panel: the helpers must be root-owned,
  executable and not group/other-writable; `./dots doctor quickshell` checks this.
- Helper tests (as your user, against a fake sysfs): `packs/quickshell/tests/test-helpers.sh`.
