# hyprland

## What & why
The Hyprland compositor with the Lua config in `configs/hypr`, plus every
program that config starts or binds keys to:

| Package | Used for |
|---|---|
| hyprpaper | wallpaper (`hyprpaper.conf`) |
| swayidle | lock before suspend (`before-sleep` only, no idle timeout) |
| slurp, grim, wl-clipboard | `scripts/screenshot.sh` (region/full, copied to the clipboard) |
| libnotify | `notify-send` for volume, brightness and screenshot notifications |
| alsa-utils | `amixer` for the volume keys |
| easyeffects | audio effects service started at login |
| network-manager-applet | `nm-applet` tray icon |
| light (AUR) | brightness keys |

The old `deps` collection (swayidle, slurp) is folded into this pack.

## System changes
- Packages (pacman): hyprland, hyprpaper, swayidle, slurp, grim, wl-clipboard,
  libnotify, alsa-utils, easyeffects, network-manager-applet.
- Package (AUR, only with `./dots apply --aur`): light.
- Symlink `~/.config/hypr` -> `configs/hypr`.

## Manual steps
- Install `light` from the AUR: `./dots apply --aur` (needs `yay`), or build it yourself.
- Log in to Hyprland from your display manager or TTY (`Hyprland`).

## Troubleshooting
- `hyprctl configerrors` lists config errors after a reload.
- Brightness keys do nothing: `light` is missing or your user may not be allowed
  to write the backlight; check `light -L`.
