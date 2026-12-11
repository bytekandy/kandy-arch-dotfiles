#!/usr/bin/env bash
# waybar custom module: live network speed (or just the icon), details in the tooltip.
#   net.sh          JSON for the bar
#   net.sh toggle   switch between speed + icon and icon only
state="${XDG_RUNTIME_DIR:-/tmp}/waybar-net"

if [ "${1:-}" = toggle ]; then
    if [ -e "$state.icononly" ]; then rm -f "$state.icononly"; else : > "$state.icononly"; fi
    exit 0
fi

icon_wifi=$'\U000f0928'; icon_eth=$'\U000f0200'; icon_off=$'\U000f092e'

iface=$(ip -o route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}')
if [ -z "$iface" ]; then
    jq -cn --arg text "offline $icon_off" '{text: $text, class: "offline", tooltip: "No connection"}'
    exit 0
fi

rx=$(<"/sys/class/net/$iface/statistics/rx_bytes")
tx=$(<"/sys/class/net/$iface/statistics/tx_bytes")
now=$(date +%s.%N)
down="0B/s"; up="0B/s"
if [ -r "$state.last" ]; then
    read -r pts prx ptx pif < "$state.last"
    if [ "$pif" = "$iface" ]; then
        read -r down up < <(awk -v n="$now" -v p="$pts" -v r="$rx" -v pr="$prx" -v t="$tx" -v pt="$ptx" '
            function fmt(b) { if (b >= 1048576) return sprintf("%.1fMB/s", b / 1048576)
                              if (b >= 1024) return sprintf("%.1fkB/s", b / 1024)
                              return sprintf("%dB/s", b) }
            BEGIN { dt = n - p; if (dt < 0.1) dt = 0.1; print fmt((r - pr) / dt), fmt((t - pt) / dt) }')
    fi
fi
echo "$now $rx $tx $iface" > "$state.last"

ip4=$(ip -4 -o addr show dev "$iface" 2>/dev/null | awk '{sub(/\/.*/, "", $4); print $4; exit}')
if [ -d "/sys/class/net/$iface/wireless" ]; then
    icon=$icon_wifi
    line=$(nmcli -t -f active,ssid,signal dev wifi list --rescan no 2>/dev/null | grep '^yes:' | head -n1)
    sig=${line##*:}; ssid=${line#yes:}; ssid=${ssid%:*}; ssid=${ssid//\\:/:}
    tip="${ssid:-$iface}  ${sig:+$sig%}"$'\n'"$ip4"$'\n'"$iface"
else
    icon=$icon_eth
    tip="$iface"$'\n'"$ip4"
fi

if [ -e "$state.icononly" ]; then text=$icon; else text="$down↓ $up↑ $icon"; text=$(printf "$text"); fi
jq -cn --arg text "$text" --arg tip "$tip" '{text: $text, class: "online", tooltip: $tip}'
