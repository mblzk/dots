# sddm

## What & why
The login screen that starts Hyprland. It always asks for the password: there is no
autologin.

The greeter runs on X11 (`x11-user`). SDDM's Wayland greeter needs weston; without it, it
failed on every boot and fell back to this same mode.

## System changes
- Package: `sddm` (pacman). An installed `sddm-git` counts as it.
- `/etc/sddm.conf.d/sddm_config.conf`: display server and no avatars. An existing file is
  backed up first.
- `/etc/sddm.conf.d/theme.conf`: selects the `spacer-dark` theme, only on machines that
  already have it. The theme is not in this repo and needs Qt 5; elsewhere SDDM uses its
  built-in theme.
- Enables `sddm.service`.

## Manual steps
Reboot, or log out, to see a changed login screen. Disable any other display manager first
(`systemctl disable gdm`), or enabling this one fails.

## Troubleshooting
- `journalctl -b -u sddm` shows why the greeter did not start.
- Locked out of the graphical login: switch to a console with Ctrl+Alt+F3, log in there and
  start `start-hyprland`.
