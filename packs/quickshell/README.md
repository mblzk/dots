# quickshell

## What & why
The Quickshell desktop shell: bar, notifications, power menu and the session's polkit agent. It runs
as a systemd user service so a crash restarts it. That matters because the same process is the
polkit agent: with no agent running, pkexec and other polkit requests are refused.

`configs/quickshell` is the base, a plain bar with only what a session cannot do without. What a
style's shell looks like is described with the style, for example in `styles/spacer/README.md`.

### Shared services
`configs/quickshell/services` holds the data and actions behind every shell: battery, network,
processor, notifications, devices, journal, power actions and more. A style links the folder
instead of copying it:

    ln -s ../../../configs/quickshell/services styles/NAME/quickshell/services

- Services know nothing of colours, sizes or panels, so a fix or a new property reaches every
  style. Nothing runs for a service that a shell does not use.
- Need something more? Extend the service. Need one of them to work differently? Make
  `services` a real folder, link the files (and `scripts`) one by one, and put your own version
  next to them.
- Hardware is discovered at startup (`services/scripts/caps.sh`), so batteries, radios,
  interfaces and the root helpers only show up when they exist.

### What every shell needs
`tests/unit/test_shells.py` checks these for base and every style:
- the commands behind Hyprland's keys: `qs ipc call bar launcher` (Super+F), `qs ipc call bar power`
  (Super+M) and `qs ipc call bar level NAME PERCENT` (volume and brightness)
- notifications (`Notices.live`); a shell with a list of past ones sets `Notices.listOpen`
- a password prompt with a `PolkitAgent`

### Launching applications
`Apps` finds and starts applications, their extra actions, shell commands and symbols. It starts them
through Hyprland: anything the bar starts itself belongs to its service and is killed when that
restarts. How often each application is used is kept in `~/.local/state/quickshell/apps.json`, for all
styles together; delete it to start over. `symbols.tsv` is generated from the Unicode names.

## System changes
- Packages: `quickshell`, `ttf-ibm-plex`, `ttf-nerd-fonts-symbols-mono` (icons) and `upower`
  (battery) (pacman).
- Links: `~/.config/quickshell` -> `configs/quickshell` or the style's, and
  `~/.config/systemd/user/quickshell.service` -> `configs/systemd-user/quickshell.service`
  (enabled as a user unit; Hyprland starts it).
- Link `~/.local/share/dbus-1/services/org.freedesktop.Notifications.service` ->
  `configs/dbus/...`: a notification sent before the bar is up starts the bar.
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
- Group `systemd-journal` for the user, so a journal panel can read
  system and kernel logs (read-only). Takes effect after logging in again.

## Manual steps
1. `./dots apply` (one sudo prompt).
2. Log out and back in. Hyprland then starts the user service, Quickshell registers as
   the polkit agent, and the journal group applies.

## Polkit agent
Only one polkit agent can serve a session. If another one is already running, Quickshell's
registration fails (logged as "An authentication agent already exists") until the next
login. The prompt shows the account polkit asks for, which is root when the user is not
in an admin group. Escape or CANCEL refuses the request.

## Troubleshooting
- Bar missing after login: `systemctl --user status quickshell`. If it crashed repeatedly
  at start it hits the start limit; fix the error shown by
  `journalctl --user -u quickshell`, then `systemctl --user reset-failed quickshell` and
  `systemctl --user start quickshell`.
- Restart after editing the config through git (a branch switch or merge can make the
  live reload fail halfway): `systemctl --user restart quickshell`.
- Charge limit or DEVICES missing in the power panel: the helpers must be root-owned,
  executable and not group/other-writable; `./dots doctor quickshell` checks this.
- Helper tests (as your user, against a fake sysfs): `packs/quickshell/tests/test-helpers.sh`.
