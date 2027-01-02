#!/usr/bin/env bash
NODE="/sys/class/power_supply/BAT0/charge_types"
BPM="/run/current-system/sw/bin/surface-bpm"

if [ "${1:-}" = "status" ]; then
    if [ -f "$NODE" ]; then
        grep -q '\[Long_Life\]' "$NODE" && echo '🔋' || echo '⚡'
    elif [ -x "$BPM" ]; then
        case "$(sudo -n "$BPM" status 2>/dev/null)" in
            limp) echo '🔋' ;;
            normal) echo '⚡' ;;
        esac
    fi
    exit 0
fi

if [ -f "$NODE" ]; then
    if grep -q '\[Long_Life\]' "$NODE"; then
        echo Standard > "$NODE"
    else
        echo Long_Life > "$NODE"
    fi
    pkill -RTMIN+8 waybar
elif [ -x "$BPM" ]; then
    sudo -n "$BPM" disengage
    sleep 0.5
    pkill -RTMIN+8 waybar
fi

