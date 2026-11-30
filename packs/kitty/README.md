# kitty

## What & why
The kitty terminal (the Hyprland `terminal` binding). Config in `configs/kitty`.

## System changes
- Package: `kitty` (pacman and apt).
- Symlink `~/.config/kitty` -> `configs/kitty`.

## Manual steps
None. Reload a running kitty with `ctrl+shift+f5`.

## Troubleshooting
`kitty --debug-config` prints the effective configuration.
