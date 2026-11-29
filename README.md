# Dotfiles

Personal desktop configs, installed by symlinking the directories in `configs/`
into `~/.config/`.

## Layout

| Path | Purpose |
|---|---|
| `configs/<name>/` | The actual config, symlinked to `~/.config/<name>` |
| `config.json` | Collections and package definitions |
| `install.sh` | Installer |
| `README.md` | This file |

## Usage

Run from the repository root:

```sh
./install.sh -c <collection> [options]
```

Options:

| Flag | Meaning |
|---|---|
| `-h`, `--help` | Show help and the available collections |
| `-c`, `--collection <name>` | Collection to install (required) |
| `-ni`, `--no-install` | Do not install packages; only link configs |
| `-nb`, `--no-backup` | Do not back up existing configs |
| `-d`, `--debug` | Verbose output |
| `--dry-run` | Print what would be done, change nothing |

Examples:

```sh
./install.sh --dry-run -c minimal      # preview
./install.sh -c archgraphical          # full graphical setup
./install.sh -ni -c minimal            # link configs only
```

## Collections

| Name | Contents |
|---|---|
| `minimal` | `nvim`, `kitty`, `ranger` |
| `archgraphical` | `minimal` + `zsh`, `hyprland`, `anyrun`, `dunst`, `quickshell`, `swaylock` |
| `deps` | Install-only runtime dependencies: `swayidle`, `slurp` |

## Package definitions

Each entry under `packages` in `config.json` may contain:

| Field | Meaning |
|---|---|
| `confSrcPath` | Source directory, relative to the repo root |
| `confTgtPath` | Destination, usually `$HOME/.config/<name>` |
| `pkgMgrName` | Package name for the detected package manager |
| `postMsg` | Message printed after a successful install/link |

A package with **both** `confSrcPath` and `confTgtPath` is linked. A package
with only `pkgMgrName` is **install-only**: it is installed but no config is
linked. Defining only one of the two paths is an error.

## Behaviour

- Existing targets are backed up to `~/.config_backed_up/<original path>`
  unless `-nb` is passed. The previous backup directory is removed first, so
  only the most recent backup is kept.
- The target is then removed and replaced with a symlink into this repo.
- `jq` is required; the installer installs it if missing (unless `-ni`).
  With `--dry-run` it never installs it: if `jq` is absent, the run exits with a
  message instead.
- The installer refuses to run outside the repository root.
- `--dry-run` skips all mutations, including package installs and `apt update`.

## Dependencies

Install the runtime extras once:

```sh
./install.sh -c deps
```

- `swayidle` — locks the screen before suspend (`before-sleep` only; no idle
  timeout).
- `slurp` — region selection for the screenshot bindings.
- `grim` and `wl-copy` are used by the screenshot script; install them with
  your package manager if they are missing.
