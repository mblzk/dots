# hyprland

## What & why
The Hyprland compositor with the Lua config in `configs/hypr`, plus every
program that config starts or binds keys to:

| Package | Used for |
|---|---|
| hyprpaper | wallpapers: a random one at login, another every 30 minutes (`hyprpaper.conf`) |
| swayidle | lock before suspend (`before-sleep` only, no idle timeout) |
| slurp, grim, wl-clipboard | `scripts/screenshot.sh` (region/full, copied to the clipboard) |
| libnotify | `notify-send` for screenshot notifications |
| alsa-utils | `amixer` for the volume keys |
| easyeffects | audio effects service started at login |
| networkmanager, network-manager-applet | networking and the `nm-applet` tray icon |
| brightnessctl | brightness keys |
| pipewire, pipewire-alsa, pipewire-pulse, wireplumber | sound; `amixer` reaches it through pipewire-alsa |
| xdg-desktop-portal-hyprland, xdg-desktop-portal-gtk | screen sharing and file dialogs for apps |

## System changes
- Packages (pacman): hyprland, hyprpaper, swayidle, slurp, grim, wl-clipboard,
  libnotify, alsa-utils, easyeffects, networkmanager, network-manager-applet,
  brightnessctl, pipewire, pipewire-alsa, pipewire-pulse, wireplumber,
  xdg-desktop-portal-hyprland, xdg-desktop-portal-gtk.
- Symlinks `~/.config/hypr` -> `configs/hypr` and `~/.config/wallpapers` ->
  `configs/wallpapers`, or the style's versions.

## Manual steps
- If NetworkManager does not manage the network yet: `sudo systemctl enable --now NetworkManager`.
- Log in to Hyprland from the login screen (the `greetd` pack) or a TTY (`start-hyprland`).

## Wallpapers
hyprpaper rotates through every image in `configs/wallpapers`, or in the style's `wallpapers`
folder; add or delete files there to change the set. Keep them as JPEG XL: JPEG leaves visible bands
in dark gradients (`cjxl -d 0.3 in.png out.jxl`).

A style needs real image files in its folder: hyprpaper skips symlinks to images. A symlink to a
whole folder works.

## Troubleshooting
- `hyprctl configerrors` lists config errors after a reload.
- Brightness keys do nothing: run `brightnessctl -c backlight` from a terminal in the
  session; it lists the backlight or says why it cannot.
