#!/usr/bin/env bash
# Open an app in a floating window, or focus it when it is already open.
# Usage: float-app.sh CLASS COMMAND...   (the window rules in hypr/lua/windowrules.lua float and centre these classes)
class=$1
shift
if hyprctl clients -j | jq -e --arg c "$class" 'any(.[]; .class == $c)' >/dev/null; then
    hyprctl dispatch "hl.dsp.focus({ window = \"class:^${class}\\$\" })" >/dev/null
else
    exec "$@"
fi
