# kitty

## What & why
The kitty terminal (the Hyprland `terminal` binding). Config in `configs/kitty`.

## System changes
- Packages: `kitty` and the Hack font (`ttf-hack` with pacman, `fonts-hack` with apt).
- Symlink `~/.config/kitty` -> `configs/kitty`.

## Manual steps
None. Reload a running kitty with `ctrl+shift+f5`.

## Troubleshooting
`kitty --debug-config` prints the effective configuration.
