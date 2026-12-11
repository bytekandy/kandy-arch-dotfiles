#!/usr/bin/env bash

ACTION=$1

# 1. Clean 'case' routing
case "$ACTION" in
    up)   wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+ ;;
    down) wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- ;;
    mute) wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
    mic)  
        wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
        if wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED; then
            notify-send -i microphone-sensitivity-muted-symbolic -h string:x-dunst-stack-tag:mic "Microphone" "Muted"
        else
            notify-send -i audio-input-microphone-symbolic -h string:x-dunst-stack-tag:mic "Microphone" "Unmuted"
        fi
        exit 0
        ;;
esac

# 2. Fetch current volume state
VOL=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{print int($2 * 100)}')

# 3. Generate Bar and Send Notification
if wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED; then
    notify-send -i audio-volume-muted-symbolic -h string:x-dunst-stack-tag:volume "Volume" "Muted"
else
    # The elegant loop, adapted for the monochrome theme
    BAR=""
    for ((i=5; i<=150; i+=5)); do
        if [ $i -le 100 ]; then
            # Normal 0-100% range (Silver)
            if [ $i -le $VOL ]; then
                BAR+="<span color='#bcbcbc'>█</span>"
            else
                BAR+="<span color='#444444'>█</span>"
            fi
        else
            # Boost 101-150% range (Pure White)
            if [ $i -le $VOL ]; then
                BAR+="<span color='#ffffff'>█</span>"
            else
                BAR+="<span color='#444444'>█</span>"
            fi
        fi
    done
    
    # Send using Dunst's native stack-tag replacement
    notify-send -i audio-volume-high-symbolic -h string:x-dunst-stack-tag:volume "Volume: ${VOL}%" "$BAR"
fi
