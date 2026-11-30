#!/bin/sh
# Read-only device inventory for the device manager. Without arguments, one line per device:
#   d|bus|addr|group|label|model|driver|runtime|control|state|active_ms|suspended_ms|wakeup|protected|path
# With "state", only what changes (cheap enough to repeat every few seconds):
#   s|bus|addr|driver|runtime|control|state|active_ms|suspended_ms|wakeup
# Both end with rfkill lines: rf|index|soft|device path.
# group: radios | wired | peripherals | core | other. "protected" mirrors qs-devctl's refusals.

rd() { cat "$1" 2>/dev/null; }
state() { # bus addr path
    drv=$(basename "$(readlink "$3/driver" 2>/dev/null)" 2>/dev/null)
    echo "$drv|$(rd "$3/power/runtime_status")|$(rd "$3/power/control")|$(rd "$3/power_state")|$(rd "$3/power/runtime_active_time")|$(rd "$3/power/runtime_suspended_time")|$(rd "$3/power/wakeup")"
}
rfkill_lines() {
    for r in /sys/class/rfkill/rfkill*; do
        [ -e "$r/device" ] || continue
        echo "rf|${r##*rfkill}|$(rd "$r/soft")|$(readlink -f "$r/device")"
    done
}

if [ "${1:-}" = state ]; then
    for d in /sys/bus/pci/devices/* /sys/bus/usb/devices/[0-9]*-*; do
        case $d in
            /sys/bus/pci/*) b=pci ;;
            *:*) continue ;; # USB interfaces, not devices
            *) b=usb ;;
        esac
        echo "s|$b|${d##*/}|$(state "$b" "${d##*/}" "$d")"
    done
    rfkill_lines
    exit 0
fi

# "addr|class name|device name" for every PCI device, from one lspci call.
names=$(lspci -mm -D 2>/dev/null | sed -n 's/^\([0-9a-f:.]*\) "\([^"]*\)" "[^"]*" "\([^"]*\)".*/\1|\2|\3/p')

prot=""
add_block() {
    [ -e "/sys/class/block/$1" ] || return 0
    prot="$prot $(readlink -f "/sys/class/block/$1")"
    for s in /sys/class/block/"$1"/slaves/*; do
        if [ -e "$s" ]; then add_block "$(basename "$s")"; fi
    done
}
src=$(findmnt -no SOURCE / 2>/dev/null | sed 's/\[.*//')
if [ -n "$src" ] && [ -e "$src" ]; then add_block "$(basename "$(readlink -f "$src")")"; fi
for st in /sys/class/drm/card*-*/status; do
    if [ -r "$st" ] && [ "$(cat "$st")" = connected ]; then prot="$prot $(readlink -f "$(dirname "$st")")"; fi
done

# sh has no local variables: helpers below use names no caller uses.
is_protected() { # realpath [class]
    case $2 in 0x0600*|0x0604*) return 0 ;; esac
    for pp in $prot; do
        case $pp in "$1"|"$1"/*) return 0 ;; esac
    done
    return 1
}

emit() { # bus addr group label model path class
    pr=0; is_protected "$6" "$7" && pr=1
    echo "d|$1|$2|$3|$4|$5|$(state "$1" "$2" "$6")|$pr|$6"
}

for d in /sys/bus/pci/devices/*; do
    addr=${d##*/}; p=$(readlink -f "$d"); class=$(rd "$d/class"); drv=$(basename "$(readlink "$d/driver" 2>/dev/null)" 2>/dev/null)
    case $class in
        0x0280*) g=radios; l=Wi-Fi ;;
        0x0d*) g=radios; l=Modem ;;
        0x0200*) g=wired; l=Ethernet ;;
        0x0403*|0x0401*) g=peripherals; l=Audio ;;
        0x03*) g=core; l=Graphics ;;
        0x0108*|0x0106*|0x0104*) g=core; l=Storage ;;
        0x0c03*) g=other; l="USB controller" ;;
        *) if [ "$drv" = thunderbolt ]; then g=wired; l=Thunderbolt; else g=other; l=$(printf '%s\n' "$names" | sed -n "s/^$addr|\([^|]*\)|.*/\1/p"); fi ;;
    esac
    model=$(printf '%s\n' "$names" | sed -n "s/^$addr|[^|]*|//p" | head -n 1)
    emit pci "$addr" "$g" "${l:-PCI device}" "${model:-$class}" "$p" "$class"
done

for d in /sys/bus/usb/devices/[0-9]*-*; do
    case ${d##*/} in *:*) continue ;; esac
    [ "$(rd "$d/bDeviceClass")" = 09 ] && continue
    classes=$(cat "$d"/*:*/bInterfaceClass 2>/dev/null | tr '\n' ' ')
    case " $classes" in
        *" e0"*) g=radios; l=Bluetooth ;;
        *" 0e"*) g=peripherals; l=Camera ;;
        *" 08"*) g=core; l=Storage ;;
        *" 03"*) g=other; l=Input ;;
        *" ff"*) g=peripherals; l=Device ;;
        *) g=other; l="USB device" ;;
    esac
    model=$(rd "$d/product"); [ -n "$model" ] || model="$(rd "$d/idVendor"):$(rd "$d/idProduct")"
    emit usb "${d##*/}" "$g" "$l" "$model" "$(readlink -f "$d")" ""
done

rfkill_lines
exit 0
