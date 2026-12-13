#!/usr/bin/env bash
# Copy the live config into this repo, one way: live files -> repo. Nothing in ~ is ever written.
# Run it before each commit. The repo layout mirrors $HOME so stow (see install.sh) can link it back.
#
#   ./sync.sh        copy, then scan the repo for secrets and hardcoded home paths
#   ./sync.sh -n     dry run: show what would change, copy nothing
#
# What gets copied is decided by the three lists below. Everything else is ignored.
# Files that the wallpaper pipeline (hypr/scripts/theme.sh) generates are excluded on purpose.

set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
SRC="${SYNC_SRC:-$HOME}"            # SYNC_SRC lets you test against a fake home

dry=()
while getopts "n" opt; do
    case "$opt" in
        n) dry=(--dry-run) ;;
        *) echo "usage: sync.sh [-n]" >&2; exit 2 ;;
    esac
done

# 1. Apps in ~/.config, copied whole except the excludes below.
CONFIG_DIRS=(hypr kitty rofi waybar dunst matugen nvim tmux btop yazi zsh systemd/user qt5ct qt6ct xdg-desktop-portal xdg-desktop-portal-yazi)
CONFIG_FILES=(user-dirs.dirs)

# 2. Files outside ~/.config, relative to ~.
HOME_FILES=(.zshenv .gitconfig
            .local/bin/battery_check.sh .local/bin/bright_ctrl.sh
            .local/bin/disk_space.sh .local/bin/update_check.sh .local/bin/vol_ctrl.sh
            .local/bin/screen-rotate .local/bin/screenshot
            .local/share/applications/yazi-kitty.desktop
            .local/share/xdg-desktop-portal/portals/yazi.portal)

# Excluded everywhere: caches and backups.
# Excluded by path: files that theme.sh / matugen regenerate for every wallpaper,
# machine-specific links, build output and nested git repos (tmux plugins are installed by tpm).
EXCLUDES=(
    '__pycache__/' '*.pyc' '*.bak' '.zcompdump*'
    /hypr/lua/colors.lua /hypr/hyprlock-colors.conf /hypr/.oldConf/
    /hypr/intel-gpu /hypr/nvidia-gpu
    /kitty/current-theme.conf /kitty/themes/.generated.conf
    /rofi/colors.rasi
    /waybar/colors.css /waybar/bin/
    /dunst/dunstrc.d/90-matugen.conf
    /btop/themes/ /yazi/flavors/ /yazi/bin/
    /tmux/theme.conf /tmux/plugins/
    /qt5ct/colors/ /qt6ct/colors/ /qt5ct/qss/ /qt6ct/qss/
    /qt5ct/qt5ct.conf /qt6ct/qt6ct.conf
    # personal pacstrap notes, the stock kitty reference, and kitty themes for wallpapers that no longer exist
    /matugen/stress-test.py
    /hypr/doc /kitty/doc.conf /kitty/themes/cobalt-sand.conf /kitty/themes/halftone-gaze.conf
    /nvim/lua/matugen_palette.lua
    # private tokens, sourced from .zshrc
    /zsh/secrets.zsh
    '/systemd/user/*.wants/' '/systemd/user/dbus-org.*'
)

filter=$(mktemp)
trap 'rm -f "$filter"' EXIT
{
    # the qt templates are written below, not copied: keep rsync from deleting them
    echo "P /qt5ct/qt5ct.conf.in"; echo "P /qt6ct/qt6ct.conf.in"
    for e in "${EXCLUDES[@]}"; do echo "- $e"; done
    for d in "${CONFIG_DIRS[@]}"; do echo "+ /$d/***"; done
    for f in "${CONFIG_FILES[@]}"; do echo "+ /$f"; done
    # parent dirs of nested entries such as systemd/user
    for d in "${CONFIG_DIRS[@]}"; do
        case "$d" in */*) echo "+ /${d%/*}/" ;; esac
    done
    echo "- *"
} > "$filter"

[ -d "$SRC/.config" ] || { echo "sync.sh: no $SRC/.config" >&2; exit 1; }
mkdir -p "$REPO/.config"

echo "== .config"
rsync -a --delete --delete-excluded --prune-empty-dirs --itemize-changes "${dry[@]}" \
    --filter="merge $filter" "$SRC/.config/" "$REPO/.config/" | grep -E '^(>f|<f|\.f|cL|\*deleting)' || true

# qt5ct/qt6ct need an absolute path in their config and cannot expand $HOME.
# Store them as templates with @HOME@; install.sh renders them for the machine.
for n in 5 6; do
    conf="$SRC/.config/qt${n}ct/qt${n}ct.conf"
    [ -f "$conf" ] && [ "${#dry[@]}" -eq 0 ] || continue
    mkdir -p "$REPO/.config/qt${n}ct"
    sed "s#$SRC#@HOME@#g" "$conf" > "$REPO/.config/qt${n}ct/qt${n}ct.conf.in"
done

echo "== files in ~"
for f in "${HOME_FILES[@]}"; do
    if [ -e "$SRC/$f" ]; then
        (cd "$SRC" && rsync -aR --itemize-changes "${dry[@]}" -- "$f" "$REPO/")
    else
        echo "missing: $f"
    fi
done | grep -E '^(>f|<f|\.f|cL|\*deleting)' || true

[ "${#dry[@]}" -eq 0 ] || exit 0

echo "== checks"
status=0
secrets=$(grep -rInEi --exclude=sync.sh --exclude-dir=.git --exclude-dir=screenshots \
    -e '(api[_-]?key|secret|token|passwd|password)[[:space:]]*[=:][[:space:]]*["'\'']?[A-Za-z0-9_./+-]{12,}' \
    -e 'BEGIN [A-Z ]*PRIVATE KEY' -e 'gh[pousr]_[A-Za-z0-9]{20,}' -e 'sk-[A-Za-z0-9_-]{20,}' \
    "$REPO" || true)
if [ -n "$secrets" ]; then
    echo "possible secrets, do NOT commit before checking:"
    echo "$secrets"
    status=1
else
    echo "no secret patterns found"
fi

paths=$(grep -rIn --exclude=sync.sh --exclude-dir=.git -F -e "/home/${USER:-$(id -un)}" "$REPO" || true)
if [ -n "$paths" ]; then
    echo "hardcoded home paths (works only for this user):"
    echo "$paths" | sed "s#^$REPO/##"
fi
exit "$status"
