#!/usr/bin/env bash
# Removable drives for waybar.
#   disks.sh status   JSON for the bar (icon, tooltip, class "mounted" while something is mounted)
# The drive panel itself is bin/dropdown disks (source in ../dropdown).
# DISKS_LSBLK_JSON points at a saved `lsblk -J` dump (used by the stress tests).
set -u
eject_icon=$'\uf052'

lsblk_json() {
    if [ -n "${DISKS_LSBLK_JSON:-}" ]; then cat "$DISKS_LSBLK_JSON"
    else lsblk -J -b -o NAME,PATH,LABEL,SIZE,FSTYPE,MOUNTPOINTS,RM,HOTPLUG,TRAN,TYPE,MODEL; fi
}

# One line per mountable partition on a removable disk: path, disk path, label, size, fstype, mountpoint, model (fields joined by the unit separator, since `read` drops empty fields split on tabs)
list() {
    lsblk_json | jq -r '
        def human: . as $b | if $b >= 1073741824 then "\(($b/1073741824*10|round)/10) GiB"
                   else "\(($b/1048576|round)) MiB" end;
        def removable: (.rm == true or .rm == "1" or .hotplug == true or .hotplug == "1" or .tran == "usb"
                        or (.type == "loop" and $ENV.DISKS_ALLOW_LOOP == "1"));
        .blockdevices[] | select(removable) as $d |
        ((($d.children // []) | map(select(.fstype != null))) as $parts |
         (if ($parts | length) > 0 then $parts elif $d.fstype != null then [$d] else [] end))[] |
        [ .path, $d.path, (.label // .name), (.size | tonumber | human), .fstype,
          ((.mountpoints // [.mountpoint]) | map(select(. != null)) | first // ""), ($d.model // "") ] | join("\u001f")'
}

case "${1:-status}" in
status)
    mapfile -t rows < <(list)
    mounted=0
    # nothing plugged in: empty text hides the module
    [ "${#rows[@]}" -eq 0 ] && { echo '{"text":"","class":"idle","tooltip":""}'; exit 0; }
    tip=""
    if [ "${#rows[@]}" -gt 0 ]; then
        tip=""
        for r in "${rows[@]}"; do
            IFS=$'\x1f' read -r path _ label size fs mp _ <<<"$r"
            [ -n "$mp" ] && { mounted=$((mounted + 1)); state="mounted at $mp"; } || state="not mounted"
            tip+="$label ($size, $fs): $state"$'\n'
        done
    fi
    [ "$mounted" -gt 0 ] && cls=mounted || cls=idle
    jq -cn --arg text "$eject_icon" --arg class "$cls" --arg tip "${tip%$'\n'}" \
        '{text: $text, class: $class, tooltip: $tip}'
    ;;
*) echo "usage: disks.sh status" >&2; exit 2 ;;
esac
