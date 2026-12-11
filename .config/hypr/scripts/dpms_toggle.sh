#!usr/bin/env bash

if pidof -x "$(basename "$0")" -o $$ >/dev/null; then
    exit 1
fi

STATE_FILE="/tmp/dpms_override"
LOG_FILE="/tmp/dpms_toggle.log"

log_action() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

if [ -f "$STATE_FILE" ]; then
    rm -f "$STATE_FILE"
    hyprctl dispatch "hl.dsp.dpms({ action = 'on' })"
    brightnessctl -sd rgb:kbd_backlight set 50%

    log_action "Override disabled. Displays ON."
else
    touch "$STATE_FILE"
    log_action "Override enabled. Display OFF in 1s..."

    sleep 1

    hyprctl dispatch "hl.dsp.dpms({ action = 'off' })"
    brightnessctl -sd rgb:kbd_backlight set 0
fi
