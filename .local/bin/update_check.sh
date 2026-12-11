#!/usr/bin/env bash

# Check if connected to the internet before searching
if ping -q -c 1 -W 1 8.8.8.8 >/dev/null; then
    UPDATES=$(checkupdates | wc -l)
    if [ "$UPDATES" -gt 0 ]; then
        notify-send -u normal "System Updates" "${UPDATES} packages are ready to upgrade."
    fi
fi
