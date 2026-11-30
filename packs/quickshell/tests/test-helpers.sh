#!/bin/bash
# Exercises the root helpers against a fake sysfs tree, as the invoking user.
# Usage: packs/quickshell/tests/test-helpers.sh   (exit 0 = all passed)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fails=0
check() { # name expected actual
    if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; fails=$((fails + 1)); fi
}

# Copies of the helpers that point at the fake tree and skip only the root check.
fake() {
    sed -e "s|^readonly SYS=/sys|readonly SYS=$t/sys|" -e "s|^readonly CONF=/etc/qs-charge-limit.conf|readonly CONF=$t/charge.conf|" \
        -e 's|\[\[ $(id -u) -eq 0 \]\]|true|' "$here/system/$1" > "$t/$1"
    chmod +x "$t/$1"
}
fake qs-devctl
fake qs-charge-limit

S=$t/sys
dev() { # bus addr relpath-under-devices class
    mkdir -p "$S/devices/$3/power" "$S/bus/$1/devices"
    ln -s "$S/devices/$3" "$S/bus/$1/devices/$2"
    echo on > "$S/devices/$3/power/control"
    echo disabled > "$S/devices/$3/power/wakeup"
    [[ -n ${4:-} ]] && echo "$4" > "$S/devices/$3/class"
    : > "$S/devices/$3/remove"
}
dev pci 0000:00:14.3 pci0000:00/0000:00:14.3 0x028000
dev pci 0000:03:00.0 pci0000:00/0000:00:1d.0/0000:03:00.0 0x010802
dev pci 0000:00:02.0 pci0000:00/0000:00:02.0 0x030000
dev pci 0000:00:1d.0 pci0000:00/0000:00:1d.0 0x060400
dev usb 1-10 pci0000:00/0000:00:14.0/usb1/1-10
echo 1 > "$S/devices/pci0000:00/0000:00:14.0/usb1/1-10/authorized"
mkdir -p "$S/bus/pci/drivers/iwlwifi" && : > "$S/bus/pci/drivers/iwlwifi/unbind" && : > "$S/bus/pci/drivers/iwlwifi/bind"
ln -s "$S/bus/pci/drivers/iwlwifi" "$S/devices/pci0000:00/0000:00:14.3/driver"
: > "$S/bus/pci/rescan"
# The real root filesystem's block device, faked under the NVMe controller.
root=$(basename "$(readlink -f "$(findmnt -no SOURCE / | sed 's/\[.*//')")")
mkdir -p "$S/devices/pci0000:00/0000:00:1d.0/0000:03:00.0/nvme/nvme0/$root" "$S/class/block"
ln -s "$S/devices/pci0000:00/0000:00:1d.0/0000:03:00.0/nvme/nvme0/$root" "$S/class/block/$root"
# A connected display on the iGPU.
mkdir -p "$S/devices/pci0000:00/0000:00:02.0/drm/card1/card1-eDP-1" "$S/class/drm"
echo connected > "$S/devices/pci0000:00/0000:00:02.0/drm/card1/card1-eDP-1/status"
ln -s "$S/devices/pci0000:00/0000:00:02.0/drm/card1/card1-eDP-1" "$S/class/drm/card1-eDP-1"
# A symlink that escapes /sys/devices.
mkdir -p "$t/outside/power" && ln -s "$t/outside" "$S/bus/pci/devices/0000:00:99.0"

run() { printf '%s\n' "$@" | "$t/qs-devctl" | tail -n +2; }

check "pm auto" "ok pm 0000:00:14.3" "$(run 'pm 0000:00:14.3 auto')"
check "pm wrote" "auto" "$(<"$S/devices/pci0000:00/0000:00:14.3/power/control")"
check "pm bad value" "err usage: pm <dev> auto|on" "$(run 'pm 0000:00:14.3 off')"
check "wake" "ok wake 0000:00:14.3" "$(run 'wake 0000:00:14.3 enabled')"
check "malformed device" "err unknown device" "$(run 'pm ../../etc auto')"
check "nonexistent device" "err unknown device" "$(run 'pm 0000:00:42.0 auto')"
check "escaping symlink" "err unknown device" "$(run 'pm 0000:00:99.0 auto')"
check "root disk protected" "err protected 0000:03:00.0" "$(run 'remove 0000:03:00.0')"
check "root disk pm protected" "err protected 0000:03:00.0" "$(run 'pm 0000:03:00.0 auto')"
check "display gpu protected" "err protected 0000:00:02.0" "$(run 'unbind 0000:00:02.0')"
check "bridge protected" "err protected 0000:00:1d.0" "$(run 'remove 0000:00:1d.0')"
check "unknown verb" "err unknown command" "$(run 'reboot now')"
check "too many args" "err too many arguments" "$(run 'pm 0000:00:14.3 auto x y')"
check "bind unknown driver" "err unknown driver" "$(run 'bind 0000:00:14.3 ../x')"
check "unbind" "ok unbind 0000:00:14.3" "$(run 'unbind 0000:00:14.3')"
check "unbind wrote" "0000:00:14.3" "$(<"$S/bus/pci/drivers/iwlwifi/unbind")"
check "remove pci" "ok remove 0000:00:14.3" "$(run 'remove 0000:00:14.3')"
check "remove usb" "ok remove 1-10" "$(run 'remove 1-10')"
check "usb deauthorized" "0" "$(<"$S/devices/pci0000:00/0000:00:14.0/usb1/1-10/authorized")"
check "rescan" "ok rescan" "$(run 'rescan')"
check "usb reauthorized" "1" "$(<"$S/devices/pci0000:00/0000:00:14.0/usb1/1-10/authorized")"
check "quit stops" "" "$(run 'quit' 'pm 0000:00:14.3 on')"
check "overlong line" "err unknown device" "$(run "pm $(printf 'a%.0s' {1..400}) auto" | head -n 1)"

# Charge limit.
B=$S/class/power_supply/BAT0
mkdir -p "$B" "$S/class/power_supply/AC"
echo Battery > "$B/type"; echo Mains > "$S/class/power_supply/AC/type"
echo 0 > "$B/charge_control_start_threshold"; echo 100 > "$B/charge_control_end_threshold"
cl() { "$t/qs-charge-limit" "$@" 2>&1; echo "rc=$?"; }
check "set 75/80" "rc=0" "$(cl set BAT0 75 80)"
check "start written" "75" "$(<"$B/charge_control_start_threshold")"
check "end written" "80" "$(<"$B/charge_control_end_threshold")"
check "saved" "BAT0 75 80" "$(<"$t/charge.conf")"
check "end too low" "qs-charge-limit: end must be 50-100 rc=1" "$(cl set BAT0 10 40 | tr '\n' ' ' | sed 's/ $//')"
check "start >= end" "qs-charge-limit: start must be below end rc=1" "$(cl set BAT0 90 90 | tr '\n' ' ' | sed 's/ $//')"
check "not a battery" "qs-charge-limit: not a battery with charge control: AC rc=1" "$(cl set AC - 80 | tr '\n' ' ' | sed 's/ $//')"
check "traversal name" "qs-charge-limit: not a battery with charge control: ../BAT0 rc=1" "$(cl set ../BAT0 - 80 | tr '\n' ' ' | sed 's/ $//')"
check "raise to 95/100" "rc=0" "$(cl set BAT0 95 100)"
check "raised start" "95" "$(<"$B/charge_control_start_threshold")"
echo 0 > "$B/charge_control_start_threshold"; echo 100 > "$B/charge_control_end_threshold"
check "restore" "rc=0" "$(cl restore)"
check "restored end" "100" "$(<"$B/charge_control_end_threshold")"
check "restored start" "95" "$(<"$B/charge_control_start_threshold")"

echo "$fails failure(s)"
exit $(( fails > 0 ))
