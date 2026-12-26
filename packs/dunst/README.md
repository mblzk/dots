# dunst

## What & why
The dunst notification daemon with the theme in `configs/dunst/dunstrc`.

## System changes
- Packages: `dunst`, `ttf-hack` (pacman).
- Symlink `~/.config/dunst` -> `configs/dunst`.

## Manual steps
None; dunst is D-Bus activated on the first notification.

## Troubleshooting
`notify-send test` should show a notification; `dunstctl debug` dumps state.
