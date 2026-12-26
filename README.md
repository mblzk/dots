# Dotfiles

Personal configs plus `dots`, the tool that installs them. A machine is a
**target** (for example `arch-laptop`). What gets installed is a set of
**packs** (one program each: its packages, config links, system files, units),
usually picked through a **collection**.

`dots` shows a plan first, changes only what differs, backs up anything it
replaces, and records what it did, so `dots uninstall` can undo it.

## Fresh machine

```sh
# Arch: git and python (dots offers to install python if it is missing)
sudo pacman -S --needed git python
git clone <this repo> ~/repos/dotfiles
cd ~/repos/dotfiles

./dots plan            # what would change; nothing is written
./dots apply           # do it (asks once; root work runs as one sudo batch)
./dots apply --aur     # also AUR packages (anyrun-git, the launcher) through yay
./dots doctor          # check the result
```

- The target is auto-detected from `/etc/os-release` plus probes (`arch-laptop` =
  Arch with a battery). If detection fails, pass `--target arch-laptop` once; it
  is remembered.
- Without arguments the target's default collection is used (`desktop` on
  `arch-laptop`, `server` on `debian-server`). After the first apply, the
  remembered selection is used.
- AUR packages are only installed with `--aur`, and need `yay`. Bootstrap yay
  yourself first (see the AUR docs); without it the AUR packages are reported as skipped.
- Debian/Ubuntu needs python3 ≥ 3.11 (Debian 12+, Ubuntu 24.04+). The
  `debian-server` target is modelled and tested, but has not been run on a real machine yet.
- Do not run `dots` as root; it asks for sudo (or run0/doas) when needed.

## Daily commands

| Command | What it does |
|---|---|
| `./dots` or `./dots plan [PACK…] [-c COLL]` | Show the plan. Exit 0 = nothing to do, 2 = changes pending, 1 = error |
| `./dots plan --full-diff` | Include full diffs of files that would change |
| `./dots plan --show-root-script` | Print the exact script that would run as root |
| `./dots apply [PACK…] [-c COLL] [--yes]` | Apply the plan |
| `./dots apply --user-only` | Only links and files in your home; nothing that needs root |
| `./dots apply --sysupgrade` | Use `pacman -Syu` instead of `-S` |
| `./dots doctor [PACK…] [-v]` | Check links, files, units, packages and the packs' own checks. Exit 1 on errors |
| `./dots uninstall PACK… [--dry-run]` | Undo a pack and restore what it replaced |
| `./dots list packs\|collections\|targets\|installed\|backups` | Inspect |
| `./dots docs [--check]` | Regenerate `docs/PACKS.md` (the per-pack reference) |

Plan symbols: `=` already right (`adopt` = already right but not yet in state; it is
recorded on apply), `+` create, `~` update something dots owns, `!` replace
something else (it is backed up first), `-` remove, `?` skipped (the note says why).

Running from another checkout or worktree: `dots` refuses if the state belongs to
a different checkout, or (before any state exists) if your links already point at
the same paths in another checkout. Otherwise every link would be moved. Pass
`--allow-repo-move` to relink deliberately. `--repo DIR` (or `DOTS_REPO`) takes
link and file sources from DIR while reading the manifests from the checkout that
contains the running `dots`. Use it to preview a worktree's manifests against the
main checkout.

## Layout

| Path | Purpose |
|---|---|
| `dots` | Shell entry point: checks python, then runs `tool/main.py` |
| `tool/dots/` | The tool (Python ≥ 3.11, stdlib only) |
| `packs/<name>/pack.toml` | What a pack installs |
| `packs/<name>/README.md` | Why it exists, system changes, manual steps, troubleshooting |
| `packs/<name>/system/` | Files a pack installs outside your home |
| `collections.toml` | Named sets of packs |
| `targets/<id>.toml` | Machines: package managers, detection, defaults |
| `probes.toml` | Read-only facts about a machine, used for detection and `when` |
| `configs/<name>/` | The actual configs, symlinked into `~/.config` |
| `docs/PACKS.md` | Generated reference of all packs, collections and targets |
| `tests/` | `unit/`, `e2e/` (fake machines), `bin/` (stub tools), `fixtures/` |

## Adding a pack

1. Create `packs/<name>/pack.toml` (the directory name is the pack name):

   ```toml
   schema = 1
   name = "foot"
   description = "foot terminal configuration"
   requires = []                     # other packs installed first
   notes = ["printed after apply"]

   [packages]                        # a missing manager key = unsupported there
   pacman = ["foot"]                 # [] = nothing to install
   apt = ["foot"]
   # aur = ["foot-git"]              # only with --aur

   [[link]]                          # symlink dst -> repo src
   src = "configs/foot"
   dst = "~/.config/foot"
   ```

   Optional sections. Unknown keys are errors, and paths are literal (only a leading `~/` is expanded):

   ```toml
   [[system_file]]                   # copied as root, under /etc/, /usr/local/ or /usr/share/polkit-1/actions/
   src = "packs/foot/system/foo.conf"
   dst = "/etc/foo.conf"
   mode = "0644"                     # owner/group default to root
   when = ["has-battery"]            # all must hold; "!name" negates

   [[unit]]
   name = "foo.service"
   scope = "system"                  # or "user"
   enable = true
   now = true

   [[group]]                         # add the invoking user to an existing group
   name = "video"

   [probes.has-foo]                  # pack-local probe
   check = "path_exists"             # glob_exists, path_exists, file_contains, command_exists, os_id, systemd_running
   path = "/dev/foo"

   [[replaces]]                      # what this pack supersedes
   kind = "xdg_autostart"            # xdg_autostart, user_unit, system_unit, package, config_line
   entry = "other-agent.desktop"     # writes ~/.config/autostart/<entry> with Hidden=true

   [[doctor]]
   name = "foo-running"
   check = "process_running"         # plus file_mode, path_secure, file_absent, file_not_contains,
   process = "foo"                   # unit_enabled, unit_active, process_absent, command (argv list)
   severity = "warn"                 # error (default), warn, info
   hint = "start it with: foo"
   doc = "README.md#troubleshooting"

   [target.debian-server]            # per-target override
   unsupported = "no display on servers"
   ```

2. Write `packs/<name>/README.md` with exactly these headings:
   `## What & why`, `## System changes`, `## Manual steps`, `## Troubleshooting`.
3. Add it to a collection in `collections.toml` if it should be installed by default.
4. Run `./dots docs`, then `./dots plan <name>`.

`dots` refuses system files that another package owns, dsts whose parent resolves
into this repo, and the same dst declared by two packs.

## Adding a target

```toml
# targets/arch-desktop.toml
id = "arch-desktop"
description = "Arch desktop PC"
inherits = "arch"                 # managers, aur_helper, default_collection come from the parent
privileged = true                 # false = never ask for root (like --user-only)

[expect]                          # auto-detection; must match exactly one target
os_id = ["arch"]
probes = ["!has-battery"]

[probe_values]                    # pin probes instead of running them
has-battery = false
```

Abstract targets (`abstract = true`) are only parents and are never selected.
A pack whose `[packages]` has no key for any of the target's managers is
unsupported there: naming it explicitly is an error, and via a collection it is skipped with a warning.

## State, backups, undo

- State: `~/.local/state/dotfiles/state.json` (or `$XDG_STATE_HOME/dotfiles`). It holds
  the checkout path, the target, the selection, and for every item whether dots
  created it, replaced it (with the backup path), or adopted it.
- Backups of things in your home: `~/.local/state/dotfiles/backups/<time>_<id>/`,
  with an `index.json`. Backups of system files: `/var/backups/dotfiles/<time>_<id>/`.
  dots never deletes backups. List them with `./dots list backups`.
- `/var/lib/dotfiles/ledger/<path>` (root-owned) records the sha of every system file
  dots installed and the first backup root made of it; `/var/lib/dotfiles/ledger-units/`
  marks the system units dots enabled. Root only removes, restores or disables what
  these entries vouch for, so an edited state.json cannot make root touch anything else.
- state.json is checked on every run; if it was edited into something dots would
  never write, dots refuses to act until you restore it or move it away.
- `./dots uninstall PACK` removes links and files only if they are still exactly
  what dots put there. It restores the recorded pre-dotfiles backup, keeps packages
  (unless `--remove-packages`, and then only those dots installed and no other
  pack needs), and leaves group memberships dots did not add. Use `--dry-run` first.

## Tests

```sh
python3 -m unittest discover -s tests -t . -v && bash -n dots && ./dots docs --check
```

The end-to-end tests run against a fake home, root and state dir with stub tools
from `tests/bin` (`DOTS_BIN_DIR`). `dots` refuses `--root` other than `/` without
`DOTS_BIN_DIR`, so tests cannot touch the real system.

## Migrating from install.sh

`config.json` is gone, and `install.sh` is a stub that only points here. Every old entry became a pack,
`archgraphical` is now `desktop`, the old `deps` collection (swayidle, slurp) is
part of the `hyprland` pack together with its other runtime dependencies, and
anyrun now installs `anyrun-git` from the AUR. On a machine set up by the old
script, the first `./dots apply` adopts the existing links without touching them.
