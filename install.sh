#!/usr/bin/env bash
# Set up these dotfiles on a fresh Arch install. Run from the cloned repo.
#
#   ./install.sh            packages, links, build, services
#   ./install.sh --no-pkgs  skip the package step
#
# It refuses to overwrite real files: if stow reports a conflict,
# move the listed file or folder away (for example to *.bak) and run it again.

set -euo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"

say() { printf '\n== %s\n' "$*"; }

if [ "${1:-}" != "--no-pkgs" ]; then
    say "official packages"
    grep -vE '^\s*(#|$)' "$REPO/packages.txt" | sudo pacman -S --needed -

    say "AUR packages"
    if command -v paru >/dev/null; then
        grep -vE '^\s*(#|$)' "$REPO/packages-aur.txt" | paru -S --needed -
    else
        echo "no AUR helper found: install these by hand:"
        grep -vE '^\s*(#|$)' "$REPO/packages-aur.txt"
    fi
fi

say "links (stow)"
mkdir -p "$HOME/.config" "$HOME/.local/bin"
mkdir -p "$HOME/.config/kitty/themes"   # matugen writes its generated kitty theme here
stow --restow --dir="$REPO" --target="$HOME" --no-folding .

say "qt configs"
# qt5ct and qt6ct need absolute paths, so they are rendered from templates instead of linked.
# An existing config is left alone (qt5ct rewrites it when you change settings).
for n in 5 6; do
    out="$HOME/.config/qt${n}ct/qt${n}ct.conf"
    if [ -e "$out" ]; then
        echo "qt${n}ct.conf exists, not touching it"
    else
        mkdir -p "$(dirname "$out")"
        sed "s#@HOME@#$HOME#g" "$REPO/.config/qt${n}ct/qt${n}ct.conf.in" > "$out"
    fi
done

say "wallpapers"
# The repo ships one image so the first login has a wallpaper. Add your own to ~/Pictures/Wallpapers (see README).
mkdir -p "$HOME/Pictures/Wallpapers/ascii"
cp -n "$REPO/wallpapers/ascii/vagabond-eye.png" "$HOME/Pictures/Wallpapers/ascii/"

say "tmux plugins"
if [ ! -d "$HOME/.config/tmux/plugins/tpm" ]; then
    git clone --depth 1 https://github.com/tmux-plugins/tpm "$HOME/.config/tmux/plugins/tpm"
fi
"$HOME/.config/tmux/plugins/tpm/bin/install_plugins" || echo "run prefix + I inside tmux to install the plugins"

say "waybar dropdown"
make -C "$HOME/.config/waybar/dropdown"

say "yazi drag and drop"
make -C "$HOME/.config/yazi/drag"

say "default apps"
# yazi (in kitty) opens folders
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
xdg-mime default yazi-kitty.desktop inode/directory
# restart the portal so file pickers use xdg-desktop-portal-yazi (started from hypr/lua/start.lua)
systemctl --user restart xdg-desktop-portal.service 2>/dev/null || true

say "timers"
systemctl --user daemon-reload
systemctl --user enable --now battery_check.timer disk_space.timer update_check.timer

say "done"
cat <<MSG
Log into Hyprland, then generate the first palette (waybar, kitty and rofi need it):

  ~/.config/hypr/scripts/theme ~/Pictures/Wallpapers/ascii/vagabond-eye.png

Add more images to ~/Pictures/Wallpapers (folders there are themes, see README).
MSG
