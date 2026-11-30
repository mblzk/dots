# quickshell

## What & why
The Quickshell status bar, popups and power widget in `configs/quickshell`,
started by Hyprland with `qs`. Uses the IBM Plex fonts.

## System changes
- Packages: `quickshell`, `ttf-ibm-plex` (pacman).
- Symlink `~/.config/quickshell` -> `configs/quickshell`.

System files, units and the polkit agent replacement are added by the bar track.

## Manual steps
None. Restart the bar with `pkill qs; qs &` or log in again.

## Troubleshooting
Run `qs` from a terminal to see QML errors.
