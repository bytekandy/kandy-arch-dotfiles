#!usr/bin/env bash

STATE_FILE="/tmp/dpms_override"
LOG_FILE="/tmp/dpms_toggle.log"

log_action() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - [SLEEP LOGIC] $1" >> "$LOG_FILE"
}

# --- BATTERY STATUS CHECK ---
is_plugged_in() {
    if grep -q "1" /sys/class/power_supply/*/online 2>/dev/null; then
        return 0
    else
        return 1
    fi
}

# --- SSH CHECK FUNC ---
check_ssh() {
    # Returns true (0) if any SSH connection is established
    ss -tn state established '( dport = :22 or sport = :22 )' | grep -q ":"
}

# --- DYNAMIC SSH CHECK ---
if check_ssh; then
    log_action "Active SSH connection detected. Locking session and monitoring state."
    pidof hyprlock || hyprlock

    # Hold the script open and check connection every 60 seconds
    while check_ssh; do
        sleep 60
    done

    log_action "SSH connection dropped. Starting 5-minute grace period..."
    sleep 300

    if check_ssh; then
        log_action "SSH reconnected during grace period. Bypassing sleep."
        exit 0
    else
        log_action "Grace period over and no active SSH. Proceeding to suspend..."
        systemctl suspend
        exit 0
    fi
fi

# --- OVERRIDE & POWER CHECK ---
if is_plugged_in; then
    # ON AC POWER
    if [ -f "$STATE_FILE" ]; then
        log_action "AC power detected + Override ACTIVE. Bypassing sleep."
        exit 0
    else
        log_action "AC power detected + Override INACTIVE. Suspending system..."
        systemctl suspend
    fi

else
    # ON BATTERY
    if [ -f "$STATE_FILE" ]; then
        log_action "Battery detected + Override ACTIVE. Starting 10-minute grace period..."

        # Wait 10 minutes (600 seconds)
        sleep 600

        # Check power during the wait
        if is_plugged_in; then
            log_action "Grace period over. AC power restored. Bypassing sleep."
            exit 0
        else
            log_action "Grace period over. Still on Battery. Suspending to save power..."
            systemctl suspend
        fi
    else
        log_action "Battery detected + Override INACTIVE. Suspending system..."
        systemctl suspend
    fi
fi
