#!/bin/sh
# The last system upgrade and what it left running:
#   "when|epoch|upgraded|installed"   from pacman's log ($1 = its path)
#   "restart|comm|count"              own processes still mapping replaced binaries/libraries
#   "kernel|release|pending"          pending=1 when the running kernel's modules are gone
log=$1
line=$(grep -n 'starting full system upgrade' "$log" 2>/dev/null | tail -n 1)
if [ -n "$line" ]; then
    n=${line%%:*}
    ts=$(printf '%s' "$line" | sed -n 's/^[0-9]*:\[\([^]]*\)\].*/\1/p')
    up=$(tail -n "+$n" "$log" | grep -c '\[ALPM\] upgraded ')
    in=$(tail -n "+$n" "$log" | grep -c '\[ALPM\] installed ')
    echo "when|$(date -d "$ts" +%s 2>/dev/null)|$up|$in"
fi

# One grep over every maps file and one ls over every exe link, instead of a fork per process.
# Only real libraries count: /etc/ld.so.cache is rewritten by every install and would match all.
{
    grep -lsE ' /(usr/)?lib(64)?/[^ ]+\.so[^ ]* \(deleted\)$' /proc/[0-9]*/maps 2>/dev/null | cut -d/ -f3
    ls -l /proc/[0-9]*/exe 2>/dev/null | sed -n 's|.* /proc/\([0-9]*\)/exe -> .* (deleted)$|\1|p'
} | sort -u | while read -r pid; do cat "/proc/$pid/comm" 2>/dev/null; done \
    | sort | uniq -c | while read -r count comm; do echo "restart|$comm|$count"; done

release=$(uname -r)
pending=0
[ -d "/usr/lib/modules/$release" ] || [ -d "/lib/modules/$release" ] || pending=1
echo "kernel|$release|$pending"
exit 0
