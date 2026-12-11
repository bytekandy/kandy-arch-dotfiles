#!/usr/bin/env bash
# Open rofi after making sure apps without an icon get a generated one.
# Usage: launch.sh [rofi arguments]   e.g. launch.sh -show drun
python3 -I "$HOME/.config/rofi/scripts/missing-icons.py" 2>/dev/null
exec rofi "$@"
