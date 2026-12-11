#!/usr/bin/env bash
# Set the wallpaper and re-theme the system from it.
#
#   theme.sh              next wallpaper of the current theme (a theme is a folder of wallpapers)
#   theme.sh IMAGE        use this image
#   theme.sh --random     random wallpaper of the current theme
#   theme.sh --theme NAME switch theme: the wallpaper you last used in it, or its first ("all" = every folder)
#   theme.sh --restore    re-paint the last wallpaper (login). Colors are already on disk.
#
# Per-wallpaper overrides (optional, named after the image without extension):
#   ~/.config/matugen/overrides/<name>.conf   shell vars: SOURCE SCHEME MODE CONTRAST
#                                             (e.g. SOURCE="#c0392b" SCHEME="scheme-vibrant")
#   ~/.config/kitty/themes/<name>.conf        a hand-made kitty theme that replaces the generated one

set -u

. "$(dirname "$(readlink -f "$0")")/wallpaper-lib.sh"
MATUGEN_CONFIG="$HOME/.config/matugen/config.toml"
OVERRIDES_DIR="$HOME/.config/matugen/overrides"
KITTY_DIR="$HOME/.config/kitty"

die() {
    echo "theme.sh: $*" >&2
    command -v notify-send >/dev/null && notify-send -u critical "Theme" "$*"
    exit 1
}

# One run at a time, so mashing the keybind cannot interleave two themes
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/theme.lock"
flock -w 10 9 || die "another theme change is stuck"

mode="next"
target=""
case "${1:-}" in
    "")        ;;
    --next)    ;;
    --random)  mode="random" ;;
    --restore) mode="restore" ;;
    --theme)   mode="theme"; target="${2:-}"; [ -n "$target" ] || die "--theme needs a name" ;;
    -*)        die "unknown option: $1" ;;
    *)         mode="path"; target="$1" ;;
esac

current=""
[ -f "$CACHE_FILE" ] && current=$(<"$CACHE_FILE")

case "$mode" in
    theme)
        if [ "$target" = all ]; then
            echo all > "$THEME_FILE"
            command -v notify-send >/dev/null && notify-send -h string:x-dunst-stack-tag:theme "Theme" "all wallpapers"
            exit 0
        fi
        mapfile -t tfiles < <(list_theme_wallpapers "$target")
        [ "${#tfiles[@]}" -gt 0 ] || die "no wallpapers in theme: $target"
        echo "$target" > "$THEME_FILE"
        wall=""
        [ -f "$LAST_DIR/$target" ] && wall=$(<"$LAST_DIR/$target")
        [ -f "$wall" ] || wall="${tfiles[0]}"
        ;;
    path)
        wall=$(realpath -- "$target" 2>/dev/null) || die "no such file: $target"
        ;;
    restore)
        wall="$current"
        if [ ! -f "$wall" ]; then
            wall="$DEFAULT_WALLPAPER"
            [ -f "$wall" ] || wall=$(list_wallpapers | head -n1)
        fi
        ;;
    random)
        wall=$(list_theme_wallpapers "$(current_theme)" | shuf -n1)
        ;;
    next)
        mapfile -t files < <(list_theme_wallpapers "$(current_theme)")
        [ "${#files[@]}" -gt 0 ] || die "no images found in $WALL_DIR"
        idx=-1
        # nothing remembered: start from the default rather than the first file
        [ -f "$current" ] || [ ! -f "$DEFAULT_WALLPAPER" ] || current="$DEFAULT_WALLPAPER"
        for i in "${!files[@]}"; do
            [ "${files[$i]}" = "$current" ] && { idx=$i; break; }
        done
        wall="${files[$(( (idx + 1) % ${#files[@]} ))]}"
        ;;
esac

[ -n "${wall:-}" ] && [ -f "$wall" ] || die "no wallpaper to use"

# 1. Paint. The daemon can still be starting at login, so wait for it.
for _ in $(seq 1 50); do
    awww query >/dev/null 2>&1 && break
    sleep 0.2
done

if [ "$mode" = "restore" ]; then
    awww img "$wall" --transition-type none || die "awww failed"
else
    anims=(fade wipe wave grow center outer left right top bottom)
    awww img "$wall" \
        --transition-type "${anims[RANDOM % ${#anims[@]}]}" \
        --transition-angle "$((RANDOM % 360))" \
        --transition-step 90 || die "awww failed"
fi

echo "$wall" > "$CACHE_FILE"
if [ "$mode" != "restore" ]; then
    # remember it for its theme, and in the recent list the picker shows first
    mkdir -p "$LAST_DIR" "$STATE_DIR"
    echo "$wall" > "$LAST_DIR/$(wall_theme "$wall")"
    { grep -vxF -- "$wall" "$STATE_DIR/recent" 2>/dev/null; echo "$wall"; } | tail -n 20 > "$STATE_DIR/recent.tmp" \
        && mv -f "$STATE_DIR/recent.tmp" "$STATE_DIR/recent"
fi

# Login restore only repaints: the generated colors from last time are still on disk.
[ "$mode" = "restore" ] && exit 0

# 2. Palette. Defaults, then the optional per-wallpaper overrides.
name=$(basename -- "$wall")
name="${name%.*}"

SOURCE=""             # empty = pick the dominant colorful color of the image
SCHEME=""             # empty = scheme-fidelity, or scheme-monochrome for greyscale images
MODE="dark"
CONTRAST="0"
# shellcheck disable=SC1090
[ -f "$OVERRIDES_DIR/$name.conf" ] && . "$OVERRIDES_DIR/$name.conf"

# matugen's own picker favours tiny vivid patches or near-black tints, so pick the source color
# ourselves. Greyscale images have none: use a neutral grey with the monochrome scheme.
if [ -z "$SOURCE" ]; then
    SOURCE=$(python3 -I "$HOME/.config/matugen/dominant-color.py" "$wall" 2>/dev/null)
    if [ -z "$SOURCE" ]; then
        SOURCE="#808080"
        SCHEME="${SCHEME:-scheme-monochrome}"
    fi
fi
SCHEME="${SCHEME:-scheme-fidelity}"

# The accent is computed from the generated palette (deepest readable tone), then handed to the
# templates. See accent.py for the rule.
palette=$(matugen --dry-run -t "$SCHEME" -m "$MODE" --contrast "$CONTRAST" -j hex \
    color hex "$SOURCE" 2>/dev/null)
accent=$(python3 -I "$HOME/.config/matugen/accent.py" <<<"$palette" 2>/dev/null)
[ -n "$accent" ] || die "could not compute the accent color for $(basename -- "$wall")"

out=$(matugen -c "$MATUGEN_CONFIG" -t "$SCHEME" -m "$MODE" --contrast "$CONTRAST" \
    --import-json-string "$accent" color hex "$SOURCE" 2>&1) || {
    echo "$out" >&2
    die "matugen failed for $(basename -- "$wall")"
}

# The monochrome scheme also greys out the ANSI hues, so give kitty a fixed muted set instead
if [ "$SCHEME" = "scheme-monochrome" ] && [ -f "$HOME/.config/matugen/ansi-greyscale.conf" ]; then
    cat "$HOME/.config/matugen/ansi-greyscale.conf" >> "$KITTY_DIR/themes/.generated.conf"
fi

# Lift any text color that is too dim for the background (guarantees readability)
python3 -I "$HOME/.config/matugen/contrast-guard.py" kitty "$KITTY_DIR/themes/.generated.conf"
python3 -I "$HOME/.config/matugen/contrast-guard.py" rofi "$HOME/.config/rofi/colors.rasi"

# Notifications pick up the new drop-in colors
dunstctl reload 2>/dev/null

# Icon tiles for apps without an icon use the accent color, so refresh them
python3 -I "$HOME/.config/rofi/scripts/missing-icons.py" 2>/dev/null

# 3. kitty: a pinned theme for this wallpaper wins over the generated one
if [ -f "$KITTY_DIR/themes/$name.conf" ]; then
    src="$KITTY_DIR/themes/$name.conf"
else
    src="$KITTY_DIR/themes/.generated.conf"
fi
if [ -f "$src" ]; then
    cp -f -- "$src" "$KITTY_DIR/current-theme.conf"
    pkill -USR1 -x kitty
fi

# 4. tmux, btop and yazi follow the terminal theme (including a pinned one)
python3 -I "$HOME/.config/matugen/terminal-tools.py" || echo "theme.sh: terminal-tools failed" >&2
tmux source-file -q "$HOME/.config/tmux/theme.conf" 2>/dev/null
pkill -USR2 -x btop 2>/dev/null

# 5. waybar, GTK and Qt follow the launcher colors
python3 -I "$HOME/.config/matugen/desktop-tools.py" || echo "theme.sh: desktop-tools failed" >&2
pkill -USR2 -x waybar 2>/dev/null
# Running GTK apps only re-read gtk.css when the theme setting changes, so bounce it.
# Only with adw-gtk3, the theme that honors the generated named colors.
gtk_theme=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")
case "$gtk_theme" in
    adw-gtk3*)
        gsettings set org.gnome.desktop.interface gtk-theme Adwaita
        gsettings set org.gnome.desktop.interface gtk-theme "$gtk_theme"
        ;;
esac
true
