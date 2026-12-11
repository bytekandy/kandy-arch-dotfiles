#!/usr/bin/env bash
# Pickers for wallpapers and themes: a full-width strip of thumbnails in rofi.
#
#   wallpaper-menu.sh           wallpapers of the current theme (Super+W)
#   wallpaper-menu.sh themes    themes, each a folder of wallpapers (Super+T)
#
# Wallpaper strip:  Enter apply, Alt+M favorite, Alt+O sort by name or hue, Alt+R random.
#   Tiles show the picture at its real shape with the palette it would produce underneath.
#   ● marks the current one, ★ favorites (listed first), then the last few used.
#   Press / to search: the search bar appears, type, Enter picks. Alt+H / Alt+L scroll the strip.
# Theme strip:      Enter applies the theme (its last used wallpaper, or its first), then opens the wallpaper strip for it. / searches too.
# Thumbnails are built and cached by wallpaper-rows.py in ~/.cache/wallpaper-thumbs.

set -u
. "$(dirname "$(readlink -f "$0")")/wallpaper-lib.sh"

HERE="$(dirname "$(readlink -f "$0")")"
THEME="$HERE/theme.sh"
ROWS="$HERE/wallpaper-rows.py"
mode="${1:-wallpapers}"

mkdir -p "$STATE_DIR"
index=$(mktemp)
rows=$(mktemp)
trap 'rm -f "$index" "$rows"' EXIT

notify() { command -v notify-send >/dev/null && notify-send -h string:x-dunst-stack-tag:theme "$1" "$2"; }

search=0   # 1 after pressing /: the same strip again, with the search bar

rofi_strip() {   # rofi_strip MESSAGE SELECTED_ROW [extra rofi args]
    local mesg="$1" sel="$2" extra=()
    shift 2
    if [ "$search" = 1 ]; then
        extra=(-theme-str 'mainbox { children: [ inputbar, message, listview ]; }')
    else
        extra=(-kb-custom-4 "slash")
    fi
    rofi -dmenu "${extra[@]}" -i -format i -theme "$HOME/.config/rofi/wallpaper.rasi" -p "" \
        -mesg "$mesg" -selected-row "$sel" \
        -kb-row-left "Control+Page_Up,Alt+h" -kb-row-right "Control+Page_Down,Alt+l" \
        -kb-mode-next "Control+Tab" -kb-mode-previous "Control+ISO_Left_Tab" "$@" < "$rows"
}

index_of() {     # index_of VALUE  ->  row number in the index file, empty when absent
    local i=0 line
    while IFS= read -r line; do
        [ "$line" = "$1" ] && { printf '%s' "$i"; return; }
        i=$((i + 1))
    done < "$index"
}

if [ "$mode" = themes ]; then
    python3 -I "$ROWS" themes --index "$index" > "$rows" || exit 1
    cur=$(current_theme)
    sel=$(index_of "$cur"); sel="${sel:-0}"
    n=$(wc -l < "$index")
    while :; do
        choice=$(rofi_strip "Themes  ·  Enter apply  ·  / search  ·  $((n - 1)) folders" "$sel")
        code=$?
        if [ "$code" = 13 ] && [ "$search" = 0 ]; then
            search=1
            [ -n "$choice" ] && sel="$choice"
            continue
        fi
        if [ "$code" = 0 ] && [ -n "$choice" ]; then
            # apply the theme, then open the wallpaper strip for it
            "$THEME" --theme "$(sed -n "$((choice + 1))p" "$index")" >/dev/null 2>&1 || exit 1
            exec "$0"
        fi
        exit 0
    done
fi

theme=$(current_theme)
sort_file="$STATE_DIR/sort"
want=""
while :; do
    sort=name; [ -f "$sort_file" ] && sort=$(<"$sort_file")
    SORT="$sort" python3 -I "$ROWS" wallpapers "$theme" --index "$index" > "$rows" || exit 1
    n=$(wc -l < "$index")
    if [ "$n" -eq 0 ]; then
        notify "Wallpapers" "No images found for theme $theme"
        exit 1
    fi
    # keep the selection on the same picture after a favorite or sort change, else start on the current one
    current=""; [ -f "$CACHE_FILE" ] && current=$(<"$CACHE_FILE")
    sel=""
    [ -n "$want" ] && sel=$(index_of "$want")
    [ -n "$sel" ] || sel=$(index_of "$current")
    sel="${sel:-0}"

    choice=$(rofi_strip "$theme  ·  $n  ·  Enter apply  ·  / search  ·  Alt+M star  ·  Alt+O sort: $sort  ·  Alt+R random" "$sel" \
        -kb-custom-1 "Alt+r" -kb-custom-2 "Alt+m" -kb-custom-3 "Alt+o")
    code=$?
    picked=""; [ -n "$choice" ] && picked=$(sed -n "$((choice + 1))p" "$index")

    case "$code" in
        0)  [ -n "$picked" ] && setsid "$THEME" "$picked" >/dev/null 2>&1 &
            break ;;
        10) setsid "$THEME" --random >/dev/null 2>&1 &
            break ;;
        11) [ -n "$picked" ] || break
            favs="$STATE_DIR/favorites"
            if grep -qxF -- "$picked" "$favs" 2>/dev/null; then
                grep -vxF -- "$picked" "$favs" > "$favs.tmp"; mv -f "$favs.tmp" "$favs"
            else
                echo "$picked" >> "$favs"
            fi
            want="$picked" ;;
        13) [ "$search" = 0 ] || break
            search=1
            want="$picked" ;;
        12) if [ "$sort" = name ]; then echo hue > "$sort_file"; else echo name > "$sort_file"; fi
            want="$picked" ;;
        *)  break ;;
    esac
done
exit 0
