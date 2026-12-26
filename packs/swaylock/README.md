# swaylock

## What & why
The screen locker used by the lock binding, the lid switch and swayidle
before suspend. `configs/swaylock` is a plain colour; a style can bring its own.

## System changes
- Packages: `swaylock`, `ttf-hack` (pacman).
- Symlink `~/.config/swaylock` -> `configs/swaylock`, or the style's version.

## Manual steps
None.

## Troubleshooting
Test with `swaylock -C ~/.config/swaylock/swaylock.conf` from a terminal.
