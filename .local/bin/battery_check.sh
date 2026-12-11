#!/usr/bin/env bash

# the battery is BAT0 on some machines and BAT1 on others
BAT=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)
[ -n "$BAT" ] || exit 0
BAT_LEVEL=$(cat "$BAT/capacity")
STATUS=$(cat "$BAT/status")
LOCK_FILE="/tmp/battery_full_notified"

# 1. Handle Low Battery
if [ "$STATUS" = "Discharging" ] && [ "$BAT_LEVEL" -le 15 ]; then
    notify-send -i battery-caution-symbolic -u critical "Battery Low" "Remaining: ${BAT_LEVEL}%"

# 2. Handle Full Battery (Only if the lock file DOES NOT exist)
elif [ "$BAT_LEVEL" -eq 100 ] && [ ! -f "$LOCK_FILE" ]; then
    notify-send -i battery-caution-symbolic -u normal "Battery Full" "Unplug the charger."
    touch "$LOCK_FILE" # Create the lock file so it doesn't spam you again

# 3. Reset the notification lock once the battery drops below 95%
elif [ "$BAT_LEVEL" -le 95 ]; then
    rm -f "$LOCK_FILE"
fi
