#!/bin/bash

# EWW workspace widget data provider for Hyprland
# Outputs a JSON array of 10 workspaces with id, name, windows count, and active state.
# Designed to be polled every second — uses exactly 2 hyprctl calls.

set -euo pipefail

# Gracefully handle hyprctl not being available
if ! command -v hyprctl &>/dev/null; then
    echo '[]'
    exit 0
fi

# Fetch workspace data. If hyprctl fails (e.g. Hyprland not running), output empty array.
workspaces_json=$(hyprctl -j workspaces 2>/dev/null) || { echo '[]'; exit 0; }
active_json=$(hyprctl -j activeworkspace 2>/dev/null) || active_json='{"id":-1}'

# Extract the active workspace id once
active_id=$(jq -r '.id // -1' <<< "$active_json")

# Build the merged array for workspaces 1-10 using a single jq invocation
jq -n \
   --argjson workspaces "$workspaces_json" \
   --argjson active_id "$active_id" \
'
# Build a lookup map: workspace id -> {name, windows}
($workspaces | map({(.id | tostring): {name: .name, windows: (.windows // 0)}}) | add) as $ws_map |

# Produce the fixed 10-element array
[
  range(1; 11) |
  . as $id |
  ($ws_map[($id | tostring)] // {name: ($id | tostring), windows: 0}) as $info |
  {
    id:       $id,
    name:     $info.name,
    windows:  $info.windows,
    active:   ($id == $active_id)
  }
]
'
