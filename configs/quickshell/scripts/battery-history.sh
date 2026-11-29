#!/bin/sh
# UPower's own on-disk log for the newest battery, last $1 seconds (default 4 h):
# "c|epoch|percent|state" and "r|epoch|watts|state" lines.
since=$(( $(date +%s) - ${1:-14400} ))
charge=$(ls -t /var/lib/upower/history-charge-*.dat 2>/dev/null | grep -v generic_id | head -n 1)
[ -n "$charge" ] || exit 0
# UPower logs only on change, so the last reading before the window seeds its start.
awk -F '\t' -v s="$since" '
    $1 < s && $3 != "unknown" { seed = $2 "|" $3 }
    $1 >= s { if (seed != "") { print "c|" s "|" seed; seed = "" } print "c|" $1 "|" $2 "|" $3 }
    END { if (seed != "") print "c|" s "|" seed }' "$charge"
rate=$(printf '%s' "$charge" | sed 's|history-charge-|history-rate-|')
[ -r "$rate" ] && awk -F '\t' -v s="$since" '$1 >= s { print "r|" $1 "|" $2 "|" $3 }' "$rate"
exit 0
