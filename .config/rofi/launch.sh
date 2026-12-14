#!/usr/bin/env bash
# Open rofi after making sure apps without an icon get a generated one.
# Usage: launch.sh [rofi arguments]   e.g. launch.sh -show drun
python3 -I "$HOME/.config/hypr/scripts/theme" icons 2>/dev/null
exec rofi "$@"
