# kitty

## What & why
The kitty terminal (the Hyprland `terminal` binding). Config in `configs/kitty`.

`tab_bar.py` draws the tabs: the path and running command of the active one, folder and program of
the others, red where a command failed. Its colours come from `colors.conf`, the one file a style
needs of its own; link the other two.

## System changes
- Packages: `kitty` and `ttf-hack` (pacman).
- Symlink `~/.config/kitty` -> `configs/kitty`.

## Manual steps
None. Reload a running kitty with `ctrl+shift+f5`. After editing `tab_bar.py`, reload twice:
kitty redraws before it drops the cached copy.

## Troubleshooting
`kitty --debug-config` prints the effective configuration.
