#!/usr/bin/env bash
# Logs every notification sent over D-Bus, one JSON object per line. Runs for the whole session
# (started from hypr/lua/start.lua). It listens on the bus instead of hooking dunst, so notifications
# are logged the moment they are sent: during do-not-disturb and across dunst restarts too.
# The panel's clear and x only touch dunst's in-memory history, never this file.
#
#   file:    $XDG_STATE_HOME/notifications/log.jsonl   (default ~/.local/state/notifications/)
#   limit:   past NOTIF_LOG_MAX bytes (default 2 MiB) the file moves to log.jsonl.1, replacing the
#            previous one, so the log stays under about twice that
#   private: files are 0600 because message bodies can contain chats
#
# Read it with:  jq -r '"\(.time)  \(.app): \(.summary)  \(.body)"' ~/.local/state/notifications/log.jsonl

umask 077
dir="${XDG_STATE_HOME:-$HOME/.local/state}/notifications"
log="$dir/log.jsonl"
max="${NOTIF_LOG_MAX:-2097152}"
mkdir -p "$dir"

# one logger at a time
exec 8> "$dir/.logger.lock"
flock -n 8 || exit 0

append() {
    {
        flock 9
        if [ -f "$log" ] && [ "$(stat -c %s "$log")" -gt "$max" ]; then
            mv -f "$log" "$log.1"
        fi
        printf '%s\n' "$1" >> "$log"
    } 9> "$dir/.lock"
}

# volume, brightness and mic popups are not worth keeping
filter='
  select(.member == "Notify") | .payload.data as $d
  | ($d[6]["x-dunst-stack-tag"].data // "") as $tag
  | select(($tag | IN("volume", "brightness", "mic")) | not)
  | { time: ((."timestamp-realtime" / 1000000 | floor) | strflocaltime("%Y-%m-%d %H:%M:%S")),
      app: $d[0], summary: ($d[3][:500]), body: ($d[4][:2000]),
      urgency: (["LOW", "NORMAL", "CRITICAL"][$d[6].urgency.data // 1]) }'

while true; do
    busctl --user monitor --json=short \
        --match "type='method_call',interface='org.freedesktop.Notifications',member='Notify'" 2>/dev/null |
        jq --unbuffered -c "$filter" |
        while IFS= read -r line; do append "$line"; done
    sleep 2
done
