# swaylock

## What & why
The screen locker used by the lock binding, the lid switch and swayidle
before suspend. Config in `configs/swaylock/swaylock.conf`.

## System changes
- Packages: `swaylock`, `ttf-hack` (pacman). The background image comes from the `hyprland` pack.
- Symlink `~/.config/swaylock` -> `configs/swaylock`.

## Manual steps
None.

## Troubleshooting
Test with `swaylock -C ~/.config/swaylock/swaylock.conf` from a terminal.
