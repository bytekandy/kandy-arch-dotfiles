#!/usr/bin/env bash

STATE_FILE="/tmp/dpms_override"
LOG_FILE="/tmp/dpms_toggle.log"

log_action() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - [LID LOGIC] $1" >> "$LOG_FILE"
}

is_plugged_in() {
    if grep -q "1" /sys/class/power_supply/*/online 2>/dev/null; then
        return 0
    else
        return 1
    fi
}

# Count connected displays. If greater than 1, an external is attached.
MONITOR_COUNT=$(/usr/bin/hyprctl monitors | grep -c "^Monitor")

if [ "$MONITOR_COUNT" -gt 1 ]; then
    log_action "External display detected ($MONITOR_COUNT total monitors). Bypassing suspend."
    exit 0
fi

# 1. Instantly turn off the screen regardless of the state
hyprctl dispatch dpms off

# 2. Evaluate power and override state
if is_plugged_in; then
    if [ -f "$STATE_FILE" ]; then
        log_action "Lid closed on AC Power + Override ACTIVE. Locking session and staying awake."
        loginctl lock-session
        exit 0
    else
        log_action "Lid closed on AC Power + Override INACTIVE. Locking and suspending..."
        loginctl lock-session
        sleep 1
        systemctl suspend
    fi
else
    log_action "Lid closed on Battery. Locking and suspending..."
    loginctl lock-session
    sleep 1
    systemctl suspend
fi
