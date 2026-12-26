# zsh

## What & why
zsh with the config in `configs/zsh/zshrc`: history, completion, aliases and `PATH`.
Settings for one machine only go in `~/.zshrc.local`, which it reads last.

## System changes
- Package: `zsh` (pacman and apt).
- Symlink `~/.zshrc` -> `configs/zsh/zshrc`. An existing file is backed up first.

## Manual steps
Make it the login shell: `chsh -s /usr/bin/zsh`, then log in again.

## Troubleshooting
- `getent passwd "$USER"` shows the current login shell.
- Installers that add lines to `~/.zshrc` now edit the repo; `git diff` shows them, and they
  usually belong in `~/.zshrc.local`.
