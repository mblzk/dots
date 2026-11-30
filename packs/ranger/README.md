# ranger

## What & why
The ranger file manager with the file-opening rules in `configs/ranger/rifle.conf`.

## System changes
- Package: `ranger` (pacman and apt).
- Symlink `~/.config/ranger` -> `configs/ranger`.

## Manual steps
None.

## Troubleshooting
If files open with the wrong program, check `rifle.conf` and run `rifle -l FILE`.
