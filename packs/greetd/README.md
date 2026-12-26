# greetd

## What & why
The login screen that starts Hyprland: greetd with our own Quickshell greeter. It asks for the
password or a fingerprint; there is no autologin. `configs/greeter` is a plain form, and a style can
bring its own.

greetd runs `/usr/local/libexec/greeter` as the user `greeter`. That starts `cage`, a compositor
that shows a single window, with the greeter in it. If either fails, a plain text login
(`agreety`) takes over.

It logs in the first regular account in `/etc/passwd` and always starts `start-hyprland`, through
that account's login shell.

Talking to greetd is the job of `configs/greeter/Login.qml`, which the greeters of styles link to. A
greeter calls `Login.submit()` with the password and, once `Login.phase` is `ready`,
`Login.launch()`. Without that second call nothing happens after a correct password.

Enter with the right password logs in at once. Enter with a wrong or empty one gives the
fingerprint reader three seconds, on machines that have `fprintd` set up. A fingerprint skips the
checks in `system-login`, such as the lock after repeated failures.

## System changes
- Packages: `greetd`, `cage`, `quickshell`, `ttf-ibm-plex`, and `kimageformats` with `libjxl` for
  the JPEG XL wallpaper (pacman).
- `/etc/greetd/dotfiles.toml`: greetd's config. The packaged `config.toml` is left alone, and
  `/etc/systemd/system/greetd.service.d/dotfiles.conf` points the service at ours.
- `/etc/pam.d/greeter-login`: the login rules described above.
- `/usr/local/libexec/greeter`: the launcher.
- `/usr/local/share/greeter/`: a copy of `configs/greeter`, or of the style's `greeter` folder. Files
  shared with the bar are symlinks in the repo, so run `./dots apply` after changing those.
- Enables `greetd.service`.

## Manual steps
1. The keyboard layout comes from `/etc/vconsole.conf`. If `XKBLAYOUT` is missing there, set it
   with `sudo localectl set-x11-keymap pl`, or the password is typed on a US layout.
2. Reboot.

## Troubleshooting
- `journalctl -b -t greeter` has the greeter's own messages, `journalctl -b -u greetd` those of
  greetd and PAM.
- Locked out of the graphical login: Ctrl+Alt+F3 opens a console. Log in there and run
  `start-hyprland`.
- `./dots uninstall greetd` stops the service at once, and the running session with it. Run it
  from a console.
