#!/bin/sh
# Prints one "kind|field|..." line per discovered capability; parsed by services/Caps.qml.
# Read-only and cheap: run once at startup and again when hardware changes.

model=$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -n 1)
echo "cpu|${model}|$(grep -c '^processor' /proc/cpuinfo)"

for p in /sys/class/power_supply/*; do
    [ "$(cat "$p/type" 2>/dev/null)" = Battery ] || continue
    end=0; start=0
    [ -e "$p/charge_control_end_threshold" ] && end=1
    [ -e "$p/charge_control_start_threshold" ] && start=1
    echo "bat|${p##*/}|$end|$start"
done

for n in /sys/class/net/*; do
    name=${n##*/}
    [ "$name" = lo ] && continue
    devtype=$(sed -n 's/^DEVTYPE=//p' "$n/uevent" 2>/dev/null)
    if [ -d "$n/wireless" ] || [ -e "$n/phy80211" ]; then kind=wifi
    elif [ "$devtype" = wwan ]; then kind=wwan
    elif [ "$devtype" = wireguard ]; then kind=wireguard
    elif [ -e "$n/tun_flags" ]; then
        # IFF_TAP (0x2) marks VM taps such as libvirt's vnetN, not VPN tunnels.
        [ $(( $(cat "$n/tun_flags") & 2 )) -ne 0 ] && continue
        kind=tun
    elif [ -e "$n/device" ] && [ "$(cat "$n/type")" = 1 ]; then kind=ethernet
    else continue
    fi
    echo "if|$name|$kind"
done

for r in /sys/class/rfkill/rfkill*; do
    [ -e "$r/type" ] || continue
    echo "rf|${r##*rfkill}|$(cat "$r/type")|$(cat "$r/name")"
done

for h in /sys/class/hwmon/hwmon*; do
    case $(cat "$h/name" 2>/dev/null) in
        coretemp|k10temp|zenpower) echo "temp|$h/temp1_input"; break ;;
    esac
done

if [ -r /var/log/pacman.log ]; then echo "pkg|pacman|/var/log/pacman.log"
elif [ -r /var/log/apt/history.log ]; then echo "pkg|apt|/var/log/apt/history.log"
fi

for t in "$TERMINAL" kitty foot alacritty wezterm xterm; do
    [ -n "$t" ] && command -v "$t" >/dev/null 2>&1 && { echo "term|$t"; break; }
done
for m in btop htop top; do
    command -v "$m" >/dev/null 2>&1 && { echo "monitor|$m"; break; }
done

# Root helpers count only when installed root-owned and not writable by anyone else.
if command -v pkexec >/dev/null 2>&1; then
    for h in qs-charge-limit qs-devctl; do
        f=/usr/local/libexec/$h
        [ -x "$f" ] && [ "$(stat -c %u "$f")" = 0 ] && [ -z "$(find "$f" -perm /022)" ] && echo "helper|$h"
    done
fi

zone=$(readlink -f /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||')
# zone1970.tab omits zones merged since 1970 (e.g. Europe/Stockholm); zone.tab lists them all.
if [ -n "$zone" ]; then
    for tab in /usr/share/zoneinfo/zone1970.tab /usr/share/zoneinfo/zone.tab; do
        [ -r "$tab" ] || continue
        coords=$(awk -F '\t' -v z="$zone" '$3 == z { print $2; exit }' "$tab")
        [ -n "$coords" ] && { echo "zone|$zone|$coords"; break; }
    done
fi

local_conf=${XDG_CONFIG_HOME:-$HOME/.config}/quickshell-local.conf
if [ -r "$local_conf" ]; then
    lat=$(sed -n 's/^lat[[:space:]]*=[[:space:]]*//p' "$local_conf" | head -n 1)
    lon=$(sed -n 's/^lon[[:space:]]*=[[:space:]]*//p' "$local_conf" | head -n 1)
    [ -n "$lat" ] && [ -n "$lon" ] && echo "loc|$lat|$lon"
fi
exit 0
