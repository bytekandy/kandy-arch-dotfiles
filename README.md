# kandy-arch-dotfiles

my arch (btw) + hyprland setup.
the whole desktop takes its colors from the wallpaper, so when i change the wallpaper everything changes with it.
dark only, sharp corners, 6px gaps.

## what follows the wallpaper

- hyprland borders and hyprlock
- kitty, tmux, btop, yazi, nvim
- rofi and the wallpaper picker
- waybar and its dropdowns (notifs, drives, power)
- dunst
- gtk 3/4 and qt 5/6
- zen browser (needs a restart to pick up the new colors)

## how it works

`hypr/scripts/theme.sh` does the job.
it sets the wallpaper with awww and runs matugen on my templates in `.config/matugen/templates`.
the python scripts next to them pick the accent, fix low contrast and write the files for the other apps.
all of that output is gitignored, so a fresh clone has no colors until you run the script once.

## wallpapers

i dont keep my wallpapers here, only one image: `wallpapers/ascii/vagabond-eye.png`.
`install.sh` copies it to `~/Pictures/Wallpapers/ascii/`.
that is where wallpapers have to be (png, jpg, jpeg or webp), put your own there too.

every folder in there is a theme.
loose images in the root are the theme `general`, and `all` is everything.
`Super+T` switches the theme, `Super+W` picks a wallpaper from the current one.

## binds i actually use

- `Super+W` wallpaper picker, press `/` to search
- `Super+T` theme picker, opens the wallpaper picker after
- `Super+Shift+W` next wallpaper
- `Super+N` notifs
- `Super+D` drives
- `Super+M` power menu
- `Super+A` launcher
- `Super+Return` kitty
- `Super+E` yazi
- `Super+B` browser
- `Super+Shift+L` lock
- `Super+P` screenshot an area (or click a window), copied. `Super+Shift+P` focused window, `Super+Alt+P` area copied and saved
- `Print` all screens, `Super+Print` focused screen, `Super+Ctrl+P` screenshot menu (delay, save or copy), `Super+Shift+O` copy the text in an area
- `Super+Shift+V` clipboard history
- `Super+Shift+R` rotate the screen 90 degrees, `Super+Alt+R` pick which screen, `Super+Ctrl+R` back to normal

file pickers (uploads, save dialogs) open yazi in a floating window (a small python portal backend in `xdg-desktop-portal-yazi`), and folders open in yazi by default. `Super+E` is yazi too. in yazi `Ctrl+n` opens a small window you can drag the selected files out of, handy for upload boxes.

screenshots are saved to `~/Pictures/Screenshots`. middle click the notification to save a copied one or to show a saved one in yazi.

in the wallpaper picker: `Alt+M` stars one, `Alt+O` changes the sort, `Alt+R` picks a random one.
in the clipboard history: `Enter` copies, `/` searches, `s` stars (starred ones stay on top and survive a wipe), `x` deletes, `w` twice wipes the history.

## install

```sh
git clone https://github.com/bytekandy/kandy-arch-dotfiles ~/Dev/dotfiles
cd ~/Dev/dotfiles
./install.sh
```

it installs the packages, links everything with stow, builds the waybar dropdown, sets up tpm and enables the timers.
stow refuses to touch real files, so if it complains move the old ones away first.

then log into hyprland and run this once for the first colors:

```sh
~/.config/hypr/scripts/theme.sh ~/Pictures/Wallpapers/ascii/vagabond-eye.png
```

## layout

the repo mirrors `$HOME` so stow can link it.

- `.config/` one folder per app
- `.local/bin/` small scripts for binds and timers
- `.zshenv` sets `ZDOTDIR`, the zsh files are in `.config/zsh`
- `wallpapers/` the one default image
- `sync.sh` and `install.sh`
- `packages.txt` and `packages-aur.txt`

## keeping the repo updated

i edit everything in `~/.config`, not here.
`./sync.sh` copies the live files into the repo (one way), then i commit.
`./sync.sh -n` shows what would change.
it also checks for secrets and hardcoded home paths.
