# zsh

## What & why
Installs zsh. This repo has no zsh config yet, so nothing is linked.

## System changes
- Package: `zsh` (pacman and apt).

## Manual steps
Make it the login shell: `chsh -s /usr/bin/zsh`, then log in again.

## Troubleshooting
`getent passwd "$USER"` shows the current login shell.
