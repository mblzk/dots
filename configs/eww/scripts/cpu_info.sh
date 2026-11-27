#!/bin/bash
# cpu_info.sh — Outputs CPU temperature and top processes as JSON for EWW widgets.
# Designed to be polled every ~2s. Prefers fast sysfs reads over `sensors`.

set -euo pipefail

# Guard: jq is required for JSON output
if ! command -v jq &>/dev/null; then
    echo '{"temp":null,"temp_unit":"°C","processes":[]}'
    exit 0
fi

# ── CPU Temperature ──────────────────────────────────────────────────────────
# Strategy: sysfs first (instant), then sensors -j (slower), then null.

get_temp() {
    # 1) Try sysfs thermal zone (fast file read)
    if [[ -r /sys/class/thermal/thermal_zone0/temp ]]; then
        local raw
        raw=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || true)
        if [[ -n "$raw" && "$raw" =~ ^[0-9]+$ ]]; then
            printf '%d' "$((raw / 1000))"
            return 0
        fi
    fi

    # 2) Try sensors -j — search for common CPU temperature keys
    if command -v sensors &>/dev/null; then
        local sensors_out
        sensors_out=$(timeout 2 sensors -j 2>/dev/null || true)
        if [[ -n "$sensors_out" ]]; then
            # Walk known CPU temperature paths in priority order
            local temp_val
            temp_val=$(printf '%s' "$sensors_out" | jq -r '
                # coretemp → Package id 0 / Tctl / Tdie
                (.. | objects | select(has("Package id 0")) | ."Package id 0"
                    | to_entries[] | select(.key | test("input|crit|max"; "i") | not)
                    | .value | select(type == "number")) //
                (.. | objects | select(has("Tctl")) | .Tctl
                    | to_entries[] | select(.key | test("input|crit|max"; "i") | not)
                    | .value | select(type == "number")) //
                (.. | objects | select(has("Tdie")) | .Tdie
                    | to_entries[] | select(.key | test("input|crit|max"; "i") | not)
                    | .value | select(type == "number")) //
                # Fallback: first "temp1_input" found anywhere
                (.. | .temp1_input? // empty | select(type == "number"))
                ' 2>/dev/null | head -1 || true)
            if [[ -n "$temp_val" && "$temp_val" != "null" ]]; then
                # sensors -j may output floats like 62.000
                printf '%d' "$(printf '%.0f' "$temp_val")"
                return 0
            fi
        fi
    fi

    # 3) Nothing worked
    return 1
}

# ── Top Processes ─────────────────────────────────────────────────────────────
# Uses ps aux (lightweight) instead of top in batch mode.

get_processes() {
    # Single awk invocation: parse ps aux, output JSON lines, pipe to jq -s
    # Columns: USER($1) PID($2) %CPU($3) %MEM($4) VSZ($5) RSS($6) TTY($7) STAT($8) START($9) TIME($10) COMMAND($11+)
    ps aux --sort=-%cpu | awk '
    NR > 1 && NR <= 6 {
        cmd = ""
        for (i = 11; i <= NF; i++) cmd = cmd $i " "
        # Extract basename: everything after last /
        n = split(cmd, parts, "/")
        base = parts[n]
        gsub(/ .*/, "", base)
        # Truncate to 15 chars
        base = substr(base, 1, 15)
        # Escape double quotes in name
        gsub(/"/, "\\\"", base)
        printf "{\"pid\":%s,\"name\":\"%s\",\"cpu\":%.1f,\"mem\":\"%s%%\"}\n", $2, base, $3, $4
    }' | jq -s '.'
}

# ── Build JSON Output ─────────────────────────────────────────────────────────

temp_val=null
if temp_raw=$(get_temp); then
    temp_val=$temp_raw
fi

processes_json=$(get_processes)

jq -n \
    --argjson temp "$temp_val" \
    --argjson procs "$processes_json" \
    '{temp: $temp, temp_unit: "°C", processes: $procs}'
