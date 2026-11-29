#!/bin/sh
# The last system upgrade and what it left running:
#   "when|epoch|upgraded|installed"   from the package log ($1 = log path, $2 = pacman|apt)
#   "restart|comm|count"              own processes still mapping replaced binaries/libraries
#   "kernel|release|pending"          pending=1 when the running kernel's modules are gone
log=$1
case $2 in
pacman)
    line=$(grep -n 'starting full system upgrade' "$log" 2>/dev/null | tail -n 1)
    if [ -n "$line" ]; then
        n=${line%%:*}
        ts=$(printf '%s' "$line" | sed -n 's/^[0-9]*:\[\([^]]*\)\].*/\1/p')
        up=$(tail -n "+$n" "$log" | grep -c '\[ALPM\] upgraded ')
        in=$(tail -n "+$n" "$log" | grep -c '\[ALPM\] installed ')
        echo "when|$(date -d "$ts" +%s 2>/dev/null)|$up|$in"
    fi
    ;;
apt)
    block=$(awk '/^Start-Date:/ { b = "" } { b = b $0 "\n" } END { printf "%s", b }' "$log" 2>/dev/null)
    ts=$(printf '%s' "$block" | sed -n 's/^Start-Date: *//p' | head -n 1)
    up=$(printf '%s' "$block" | sed -n 's/^Upgrade: //p' | grep -o '), ' | wc -l)
    in=$(printf '%s' "$block" | sed -n 's/^Install: //p' | grep -o '), ' | wc -l)
    [ -n "$ts" ] && echo "when|$(date -d "$ts" +%s 2>/dev/null)|$((up + 1))|$in"
    ;;
esac

for p in /proc/[0-9]*; do
    # Only real libraries: /etc/ld.so.cache is rewritten by every install and would match everything.
    if grep -qs -E ' /(usr/)?lib(64)?/[^ ]+\.so[^ ]* \(deleted\)$' "$p/maps" 2>/dev/null || readlink "$p/exe" 2>/dev/null | grep -q ' (deleted)$'; then
        cat "$p/comm" 2>/dev/null
    fi
done | sort | uniq -c | while read -r count comm; do echo "restart|$comm|$count"; done

release=$(uname -r)
pending=0
[ -d "/usr/lib/modules/$release" ] || [ -d "/lib/modules/$release" ] || pending=1
echo "kernel|$release|$pending"
exit 0
