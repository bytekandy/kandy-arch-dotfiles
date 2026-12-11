#!/usr/bin/env bash

# Check root partition usage percentage
USAGE=$(df / | awk 'NR==2 {print $5}' | sed 's/%//')

if [ "$USAGE" -ge 90 ]; then
    notify-send -u critical "Storage Critical" "Root partition is ${USAGE}% full!"
fi
