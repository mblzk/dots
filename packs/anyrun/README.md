# anyrun

## What & why
The anyrun launcher (the Hyprland `menu` binding), styled by `configs/anyrun`.

## System changes
- Package (AUR, only with `./dots apply --aur`): anyrun-git. There is no
  `anyrun` package in the official repos; the old config.json named one that did not exist.
- Symlink `~/.config/anyrun` -> `configs/anyrun`.

## Manual steps
Without `--aur` the package is skipped; install `anyrun-git` with your AUR helper.

## Troubleshooting
Run `anyrun` from a terminal to see plugin load errors.
