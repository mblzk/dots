#!/usr/bin/env bash
# screenshot.sh — save a screenshot and copy it to the clipboard.
# Usage: screenshot.sh [region|full]
set -euo pipefail

mode="${1:-region}"
dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"
mkdir -p "$dir"
file="$dir/$(date +%Y%m%d-%H%M%S).png"

case "$mode" in
    region)
        command -v slurp >/dev/null || { notify-send -a "Screenshot" "slurp is not installed"; exit 1; }
        geom=$(slurp) || exit 0          # cancelled with Escape / right click
        grim -g "$geom" "$file"
        ;;
    full)
        grim "$file"
        ;;
    *)
        echo "usage: $0 [region|full]" >&2
        exit 2
        ;;
esac

if command -v wl-copy >/dev/null; then
    wl-copy < "$file"
fi
notify-send -a "Screenshot" -i "$file" -r 910 "Screenshot saved" "$file"
