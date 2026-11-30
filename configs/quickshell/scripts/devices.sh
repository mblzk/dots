#!/bin/sh
# Read-only device inventory for the device manager. Without arguments, one line per device:
#   d|bus|addr|group|label|model|driver|runtime|control|state|active_ms|suspended_ms|wakeup|protected|path
# With "state", only what changes (cheap enough to repeat every few seconds):
#   s|bus|addr|driver|runtime|control|state|active_ms|suspended_ms|wakeup
# Both end with rfkill lines: rf|index|soft|device path.
# group: radios | wired | peripherals | core | other. "protected" mirrors qs-devctl's refusals.
# Strings that devices supply (USB product names) are stripped of "|" and control characters.

# sh has no local variables: every helper below uses names no caller uses.
attr() { # file -> $v, without forking
    v=""
    [ -r "$1" ] && read -r v < "$1" 2>/dev/null
    return 0
}

state_of() { # device dir -> $st (driver|runtime|control|state|active|suspended|wakeup)
    sd=""
    if [ -L "$1/driver" ]; then sd=$(readlink "$1/driver"); sd=${sd##*/}; fi
    attr "$1/power/runtime_status"; s1=$v
    attr "$1/power/control"; s2=$v
    attr "$1/power_state"; s3=$v
    attr "$1/power/runtime_active_time"; s4=$v
    attr "$1/power/runtime_suspended_time"; s5=$v
    attr "$1/power/wakeup"; s6=$v
    st="$sd|$s1|$s2|$s3|$s4|$s5|$s6"
}

rfkill_lines() {
    for r in /sys/class/rfkill/rfkill*; do
        [ -e "$r/device" ] || continue
        attr "$r/soft"
        echo "rf|${r##*rfkill}|$v|$(readlink -f "$r/device")"
    done
}

if [ "${1:-}" = state ]; then
    for d in /sys/bus/pci/devices/* /sys/bus/usb/devices/[0-9]*-*; do
        case $d in
            /sys/bus/pci/*) b=pci ;;
            *:*) continue ;; # USB interfaces, not devices
            *) b=usb ;;
        esac
        state_of "$d"
        echo "s|$b|${d##*/}|$st"
    done
    rfkill_lines
    exit 0
fi

clean() { printf '%s' "$1" | tr -d '|' | tr -c '[:print:]' ' '; }

# "addr|class name|device name" for every PCI device, from one lspci call.
names=$(lspci -mm -D 2>/dev/null | sed -n 's/^\([0-9a-f:.]*\) "\([^"]*\)" "[^"]*" "\([^"]*\)".*/\1|\2|\3/p')

# Same rules as qs-devctl: block devices behind every mount and swap (btrfs members too),
# displays in use, all bridges; storage and USB stay protected if / can't be resolved.
prot=""
storage_unknown=1
add_block() {
    [ -e "/sys/class/block/$1" ] || return 1
    prot="$prot $(readlink -f "/sys/class/block/$1")"
    for sl in /sys/class/block/"$1"/slaves/*; do
        if [ -e "$sl" ]; then add_block "${sl##*/}" || true; fi
    done
    return 0
}
add_source() { # source [uuid] -> 0 if any block device was added
    as=${1%%\[*}; af=1
    case $as in
        /dev/*..*) ;;
        /dev/*) if [ -e "$as" ]; then bn=$(readlink -f "$as"); add_block "${bn##*/}" && af=0; fi ;;
    esac
    if [ -n "${2:-}" ] && [ -d "/sys/fs/btrfs/$2/devices" ]; then
        for m in "/sys/fs/btrfs/$2/devices"/*; do
            if [ -e "$m" ]; then add_block "${m##*/}" && af=0; fi
        done
    fi
    return $af
}
# Here-documents rather than pipes, so the loops run in this shell and keep $prot.
root_mount=$(findmnt -no SOURCE,UUID / 2>/dev/null)
while read -r src uuid; do
    if add_source "$src" "$uuid"; then storage_unknown=0; fi
done <<EOF
$root_mount
EOF
all_mounts=$(findmnt -rno SOURCE,UUID 2>/dev/null)
while read -r src uuid; do add_source "$src" "$uuid" || true; done <<EOF
$all_mounts
EOF
while read -r sw rest; do
    case $sw in /dev/*) add_source "$sw" || true ;; esac
done < /proc/swaps
for dst in /sys/class/drm/card*-*/status; do
    attr "$dst"
    if [ "$v" = connected ]; then prot="$prot $(readlink -f "${dst%/status}")"; fi
done

is_protected() { # realpath bus [class]
    case $3 in 0x06*) return 0 ;; esac
    if [ "$storage_unknown" = 1 ]; then
        [ "$2" = usb ] && return 0
        case $3 in 0x01*|0x0c03*) return 0 ;; esac
    fi
    for pp in $prot; do
        case $pp in "$1"|"$1"/*) return 0 ;; esac
    done
    return 1
}

emit() { # bus addr group label model path class
    pr=0; is_protected "$6" "$1" "$7" && pr=1
    state_of "$6"
    echo "d|$1|$2|$3|$(clean "$4")|$(clean "$5")|$st|$pr|$6"
}

for d in /sys/bus/pci/devices/*; do
    addr=${d##*/}; p=$(readlink -f "$d"); attr "$d/class"; class=$v
    drv=""; if [ -L "$d/driver" ]; then drv=$(readlink "$d/driver"); drv=${drv##*/}; fi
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
    attr "$d/bDeviceClass"; [ "$v" = 09 ] && continue
    classes=$(cat "$d"/*:*/bInterfaceClass 2>/dev/null | tr '\n' ' ')
    case " $classes" in
        *" e0"*) g=radios; l=Bluetooth ;;
        *" 0e"*) g=peripherals; l=Camera ;;
        *" 08"*) g=core; l=Storage ;;
        *" 03"*) g=other; l=Input ;;
        *" ff"*) g=peripherals; l=Device ;;
        *) g=other; l="USB device" ;;
    esac
    attr "$d/product"; model=$v
    if [ -z "$model" ]; then attr "$d/idVendor"; model=$v; attr "$d/idProduct"; model="$model:$v"; fi
    emit usb "${d##*/}" "$g" "$l" "$model" "$(readlink -f "$d")" ""
done

rfkill_lines
exit 0
