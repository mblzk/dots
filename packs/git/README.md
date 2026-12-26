# git

## What & why
The git identity and settings shared by every machine, in `configs/git/config`. The email
is GitHub's noreply address, so commits are linked to the account without showing a real one.

Git reads `~/.gitconfig` after this file, so anything for one machine only (credential
helpers, a work identity) goes there and stays out of the repo.

## System changes
- Package: `git` (pacman and apt).
- Symlink `~/.config/git/config` -> `configs/git/config`.

## Manual steps
- `touch ~/.gitconfig` on a new machine. `git config --global` writes to that file if it
  exists, and otherwise into this repo's copy.
- If `~/.gitconfig` has a `[user]` section it wins over this one; `dots` warns about it.

## Troubleshooting
`git config --show-origin --get user.email` shows which file a value comes from.
