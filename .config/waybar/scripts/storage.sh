#!/usr/bin/env bash
# waybar custom module: /home usage in the bar, / and /home together in the tooltip.
disk=$'\U000f02ca'
line() { # mountpoint -> "percent used total"
    df -B1 --output=pcent,used,size "$1" | awk 'NR==2 { gsub("%", "", $1); printf "%s %.1f %.1f", $1, $2/1073741824, $3/1073741824 }'
}
read -r rp ru rt <<<"$(line /)"
read -r hp hu ht <<<"$(line /home)"
tip=$(printf '/       %s%%   %s of %s GiB\n/home   %s%%   %s of %s GiB' "$rp" "$ru" "$rt" "$hp" "$hu" "$ht")
jq -cn --arg text "${hp}% $disk" --arg tip "$tip" '{text: $text, tooltip: $tip}'
