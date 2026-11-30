# nvim

## What & why
Neovim with the general editor setup in `configs/nvim` (lazy.nvim plugins,
LSP, keymaps). Linked to `~/.config/nvim`.

## System changes
- Package: `neovim` (pacman and apt).
- Symlink `~/.config/nvim` -> `configs/nvim`.

## Manual steps
Start `nvim` once so lazy.nvim installs the plugins (needs `git` and network).

## Troubleshooting
- `:checkhealth` inside Neovim.
- `./dots doctor nvim` shows whether the link still points into this repo.
