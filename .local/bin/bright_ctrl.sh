#!/usr/bin/env bash

ACTION=$1

# 1. Clean 'case' routing
case "$ACTION" in
    up)   brightnessctl -e4 -n2 set 5%+ ;;
    down) brightnessctl -e4 -n2 set 5%- ;;
esac

# 2. Fetch current brightness percentage
BRIGHT=$(brightnessctl i | grep -oP '\(\K[^%]+')

# 3. Calculate how many blocks to fill (out of 30 total blocks)
FILLED=$(( (BRIGHT * 30) / 100 ))

# 4. Generate the Custom Pango ASCII Bar
BAR=""
for ((i=1; i<=30; i++)); do
    if [ $i -le $FILLED ]; then
        # Filled blocks (Silver)
        BAR+="<span color='#bcbcbc'>█</span>"
    else
        # Empty blocks (Dark Grey)
        BAR+="<span color='#444444'>█</span>"
    fi
done

# 5. Send the Notification
notify-send -i display-brightness-symbolic -h string:x-dunst-stack-tag:brightness "Brightness: ${BRIGHT}%" "$BAR"
