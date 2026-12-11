# Dotfiles

Arch Linux and Hyprland (Lua config), themed entirely from the current wallpaper.
Dark only.
Change the wallpaper and the whole desktop changes colors with it.

## What is themed

- Hyprland borders and hyprlock
- kitty, tmux, btop, yazi, nvim
- rofi launcher and the wallpaper picker
- waybar and its notification, drives and power dropdowns
- dunst notifications
- GTK 3 and 4, Qt 5 and 6
- Zen browser (restart it after a change)

## How the theming works

`hypr/scripts/theme.sh` is the entry point.
It paints the wallpaper with awww, then runs matugen with the templates in `.config/matugen/templates`.
The helpers in `.config/matugen` pick the accent, guard the contrast and write the tool-specific files.
Every generated file is listed in `.gitignore`, so a fresh clone has none until the first run.

## Wallpapers

The repo ships a single image, `wallpapers/ascii/vagabond-eye.png`, which `install.sh` copies to `~/Pictures/Wallpapers/ascii/`.
Put your own images in `~/Pictures/Wallpapers` (png, jpg, jpeg or webp).
The folder is read recursively.

Each sub-folder is a theme:

```
~/Pictures/Wallpapers/
  ascii/            theme "ascii"
  pixel-city/       theme "pixel-city"
  some-image.png    loose files form the theme "general"
```

`Super + T` switches theme.
`all` means every folder at once.
Set `WALLPAPER_DIR` to read another folder.
The fallback wallpaper at login is `ascii/vagabond-eye.png` when it exists, else the first image found.
To change it, set `DEFAULT_WALLPAPER`.

## Keybinds

| Keys | Action |
| --- | --- |
| `Super + W` | Wallpaper picker for the current theme |
| `Super + T` | Theme picker, then the wallpaper picker for it |
| `Super + Shift + W` | Next wallpaper in the current theme |
| `Super + N` | Notifications panel |
| `Super + D` | Drives panel |
| `Super + M` | Power menu |
| `Super + A` | App launcher |
| `Super + Return` | Terminal |
| `Super + E` | File manager |
| `Super + B` | Browser |
| `Super + Shift + L` | Lock |

In the pickers, press `/` to search.
Wallpaper picker extras: `Alt+M` favorite, `Alt+O` sort, `Alt+R` random.

## Layout

The repo mirrors `$HOME`, so GNU stow can link it back.

```
.config/       one folder per app
.local/bin/    small helper scripts used by binds and timers
.zshenv        sets ZDOTDIR, the zsh files are in .config/zsh
.gitconfig
wallpapers/    one default image, see Wallpapers below
packages.txt, packages-aur.txt, install.sh, sync.sh
```

## Install

```sh
git clone <this repo> ~/Dev/dotfiles
cd ~/Dev/dotfiles
./install.sh
```

The script installs packages, links the files with stow, builds the waybar dropdown and enables the user timers.
Stow stops on any real file in the way, so move such files aside first.

After the first login, generate the palette once:

```sh
~/.config/hypr/scripts/theme.sh ~/Pictures/Wallpapers/ascii/vagabond-eye.png
```

## Updating the repo

The live config in `~/.config` is the source of truth.
Run `./sync.sh` to copy it into this repo, one way, then review and commit.
`./sync.sh -n` shows what would change.
`./sync.sh` also scans for secret patterns and hardcoded home paths.
