# Shared by theme.sh and wallpaper-menu.sh. Source it, do not run it.

WALL_DIR="${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
CACHE_FILE="$HOME/.cache/current_wallpaper"

# All wallpapers, sorted. Subfolders count, hidden files and folders (like .old) do not.
list_wallpapers() {
    find -L "$WALL_DIR" -name '.*' -prune -o -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) -print | sort
}

# Used when there is no remembered wallpaper yet (first run, cache wiped)
DEFAULT_WALLPAPER="${DEFAULT_WALLPAPER:-$WALL_DIR/ascii/vagabond-eye.png}"

# ---- themes: every folder of wallpapers is a theme; images lying directly in WALL_DIR are "general" ----
THEME_FILE="$HOME/.cache/current_theme"          # a theme name, or "all"
LAST_DIR="$HOME/.cache/wallpaper-last"           # the last wallpaper used in each theme
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wallpapers"   # favorites and recent (worth keeping)

wall_theme() {
    local rel="${1#"$WALL_DIR"/}"
    case "$rel" in */*) printf '%s' "${rel%%/*}" ;; *) printf 'general' ;; esac
}

# The current theme, "all" when none is set or its folder is gone
current_theme() {
    local t=""
    [ -f "$THEME_FILE" ] && t=$(<"$THEME_FILE")
    [ -n "$t" ] || t=all
    if [ "$t" != all ] && [ -z "$(list_theme_wallpapers "$t" | head -n1)" ]; then t=all; fi
    printf '%s' "$t"
}

list_theme_wallpapers() {
    if [ "$1" = all ]; then
        list_wallpapers
    else
        local f
        while IFS= read -r f; do
            [ "$(wall_theme "$f")" = "$1" ] && printf '%s\n' "$f"
        done < <(list_wallpapers)
    fi
}
