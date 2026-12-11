#!/usr/bin/env bash
# waybar custom module: notification count and do-not-disturb state (JSON).
n=$(dunstctl count history 2>/dev/null || echo 0)
if [ "$(dunstctl is-paused 2>/dev/null)" = true ]; then
    icon=$'\U000f009b'
    cls=dnd
    tip="DND on"
else
    icon=$'\U000f009a'
    cls=idle
    tip="DND off"
fi
jq -cn --arg text "$n $icon" --arg class "$cls" \
    --arg tip "$tip"$'\n'"$n in history" \
    '{text: $text, class: $class, tooltip: $tip}'
