# kandy-arch-dotfiles

my arch (btw) + hyprland setup.
the whole desktop takes its colors from the wallpaper, so when i change the wallpaper everything changes with it.
dark only, sharp corners, 6px gaps.

## what follows the wallpaper

- hyprland borders and hyprlock
- kitty, tmux, btop, yazi, nvim
- rofi and the wallpaper picker
- waybar and its dropdowns (notifs, drives, power, clipboard)
- dunst
- gtk 3/4 and qt 5/6
- zen browser (needs a restart to pick up the new colors)

## how it works

`hypr/scripts/theme` does the job.
it sets the wallpaper with awww and runs matugen on my templates in `.config/matugen/templates`.
it picks the accent, fixes low contrast and writes the files for the other apps itself (one Python program, hypr/scripts/theme_impl.py; hypr/scripts/theme_icons.py is split out so rofi's launcher stays fast).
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
- `Super+X` power menu, then `L` lock, `E` logout, `U` suspend, `R` reboot, `S` shutdown
- `Super+A` launcher
- `Super+Return` kitty
- `Super+E` yazi, in a floating window
- `Super+F` fullscreen
- `Super+Shift+F` toggle floating (a tiled window floats at 75% of its size, centered under the bar)
- `Super+Shift+h/j/k/l` move the window (swaps a tiled one, slides a floating one)
- `Super+Ctrl+h/j/k/l` resize the window
- `Super+backslash` flip the split direction of the focused window
- `Super+S` scratchpad, `Super+Shift+S` send the window to it (it scrolls sideways, columns are half the screen). `Super+Shift+1-9` moves the window back to a normal workspace
- `Super+O` keep awake: the screen goes dark and the laptop does not suspend on AC, a cup shows in waybar, press again to undo
- `Super+B` browser
- `Super+V` clipboard history
- `Super+Shift+Escape` task manager (btop), floating
- `Super+Shift+N` network manager (nmtui), floating
- `Super+P` screenshot an area (or click a window), copied
- `Super+Shift+P` focused window
- `Super+Alt+P` area, copied and saved
- `Print` all screens
- `Super+Print` focused screen
- `Super+Ctrl+P` screenshot menu (delay, copy or save)
- `Super+Shift+O` copy the text in an area (ocr)
- `Super+Shift+R` rotate the screen 90 degrees
- `Super+Alt+R` pick which screen to rotate
- `Super+Ctrl+R` back to normal

in the wallpaper picker: `Alt+M` stars one, `Alt+O` changes the sort, `Alt+R` picks a random one.

in the clipboard history: `Enter` copies, `/` searches, `s` stars, `x` deletes, `w` twice wipes.
starred ones stay on top and survive a wipe.
it needs `cliphist`, and the watchers that fill it start from `hypr/lua/start.lua`.

## things i wrote myself

- **screenshot** (`.local/bin/screenshot`) replaces grimblast.
  it freezes the screen while you select, can wait a few seconds first, and sends a notification with a thumbnail.
  middle click the notification to save a copied shot or to show a saved one in yazi.
  shots are saved to `~/Pictures/Screenshots`.
- **screen-rotate** (`.local/bin/screen-rotate`) rotates the focused screen or any screen you pick.
  it lasts until the next hyprland reload.
- **clipboard popup** is a panel in `waybar/dropdown/dropdown.c`, next to notifs and drives.
- **caffeine** (`.config/hypr/scripts/caffeine.sh`) is the one place that decides about sleep, hypridle and the lid call it.
  idle is 5 min lock, 10 min screen off, 15 min suspend.
  keep awake (`Super+O`) stops the suspend on AC, on battery it only gets 10 more minutes.
  an open ssh connection stops it too, until 5 minutes after it ends.
  closing the lid with an external screen switches the panel off and keeps going, alone it locks and suspends.
  it does not suspend if the lock screen did not start.
  decisions go to the journal: `journalctl --user -t caffeine`.
- **timers** (`.config/systemd/user`): battery alerts every minute (low, critical, full, each said once), disk space hourly, package updates four times a day (only says it when the list changed).
- **file picker**: uploads and save dialogs open yazi in a floating window.
  that is a small python portal backend in `xdg-desktop-portal-yazi`, it starts with hyprland.
  folders open in yazi by default too.
- **drag and drop**: `Ctrl+n` in yazi opens a small window with the selected files, drag them from there into a browser upload box.
  the source is in `.config/yazi/drag`.

## install

```sh
git clone https://github.com/bytekandy/kandy-arch-dotfiles ~/Dev/dotfiles
cd ~/Dev/dotfiles
./install.sh
```

it installs the packages, links everything with stow, builds the waybar dropdown and the yazi drag helper, sets up tpm, makes yazi the default for folders and enables the timers.
stow refuses to touch real files, so if it complains move the old ones away first.

then log into hyprland and run this once for the first colors:

```sh
~/.config/hypr/scripts/theme ~/Pictures/Wallpapers/ascii/vagabond-eye.png
```

## layout

the repo mirrors `$HOME` so stow can link it.

- `.config/` one folder per app
- `.local/bin/` small scripts for binds and timers
- `.local/share/` the yazi launcher and the portal registration
- `.zshenv` sets `ZDOTDIR`, the zsh files are in `.config/zsh`
- tokens go in `~/.config/zsh/secrets.zsh`, it is sourced by `.zshrc` and never synced
- `wallpapers/` the one default image
- `sync.sh` and `install.sh`
- `packages.txt` and `packages-aur.txt`

## keeping the repo updated

i edit everything in `~/.config`, not here.
`./sync.sh` copies the live files into the repo (one way), then i commit.
`./sync.sh -n` shows what would change.
it also checks for secrets and hardcoded home paths.
