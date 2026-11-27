#!/bin/bash
# net.sh — emit {iface, up, down} for the default-route interface, in KiB/s.
# Designed to be polled every second by eww. Rates are computed from
# /proc/net/dev deltas kept in a small state file.

set -euo pipefail

state="${XDG_RUNTIME_DIR:-/tmp}/eww-net.state"

# Prefer the interface carrying the default route.
iface=$(ip route show default 2>/dev/null | awk '
    { for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit } }')

# Fallback: first non-virtual interface that has seen traffic.
if [[ -z "$iface" ]]; then
    iface=$(awk '
        NR > 2 {
            gsub(":", "", $1)
            if ($1 ~ /^(lo|virbr[0-9]*|docker[0-9]*|veth.*|tun[0-9]*|tap[0-9]*|br-.*|vnet.*)$/) next
            if ($2 + $10 > 0) { print $1; exit }
        }' /proc/net/dev)
fi

if [[ -z "$iface" ]]; then
    echo '{"iface":"","up":0,"down":0}'
    exit 0
fi

now=$(date +%s)
tmp="${state}.$$"

awk -v want="$iface" -v state="$state" -v out="$tmp" -v now="$now" '
    BEGIN {
        if ((getline line < state) > 0) {
            split(line, p, " ")
            prev_if = p[1]; prev_rx = p[2] + 0; prev_tx = p[3] + 0; prev_t = p[4] + 0
        }
        close(state)
    }
    FNR > 2 {
        gsub(":", "", $1)
        if ($1 == want) { rx = $2 + 0; tx = $10 + 0; found = 1 }
    }
    END {
        if (!found) {
            print "{\"iface\":\"" want "\",\"up\":0,\"down\":0}"
            exit
        }
        dt = (prev_if == want && prev_t > 0) ? (now - prev_t) : 1
        if (dt <= 0) dt = 1
        # $2 is RX (download), $10 is TX (upload)
        down = (prev_if == want && rx >= prev_rx) ? (rx - prev_rx) / dt : 0
        up   = (prev_if == want && tx >= prev_tx) ? (tx - prev_tx) / dt : 0
        printf "{\"iface\":\"%s\",\"up\":%.1f,\"down\":%.1f}\n", want, up / 1024, down / 1024
        printf "%s %s %s %s\n", want, rx, tx, now > out
        close(out)
    }' /proc/net/dev

if [[ -f "$tmp" ]]; then
    mv -f "$tmp" "$state"
fi
