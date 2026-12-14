#!/usr/bin/env bash
NODE="/sys/class/power_supply/BAT0/charge_types"

if [ ! -f "$NODE" ]; then
    exit 0
fi

if grep -q '\[Long_Life\]' "$NODE"; then
    echo Standard > "$NODE"
else
    echo Long_Life > "$NODE"
fi

pkill -RTMIN+8 waybar

