#!/bin/bash
# workspace_scroll.sh — map an eww :onscroll direction to the previous/next workspace.
set -euo pipefail

command -v hyprctl >/dev/null 2>&1 || exit 0

case "${1:-}" in
    up)   hyprctl dispatch workspace e-1 ;;
    down) hyprctl dispatch workspace e+1 ;;
esac
