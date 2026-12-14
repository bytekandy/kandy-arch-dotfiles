"""Give every app without an icon a generated monogram icon. Kept out of theme_impl.py on purpose:
`theme icons` runs on every rofi launch (rofi/launch.sh), so it must stay cheap to import.

Rofi shows nothing for apps whose desktop entry names an icon that no installed theme has
(Icon=minecraft, Icon=hwloc, ...), which leaves ragged blank spots in the list. For each such name
this writes a small SVG tile (first letter of the app in the light text color, outlined in the
accent color) into ~/.local/share/icons/hicolor/scalable/apps, where rofi finds it like any other
icon. It is cheap when nothing changed (a stamp file short-circuits it).
Our files start with a marker comment, real icons are never touched.
Standard library only.
"""
import configparser
import glob
import hashlib
import json
import os
import re
import subprocess

HOME = os.path.expanduser("~")
COLORS = f"{HOME}/.config/rofi/colors.rasi"
ICONS_OUT = f"{HOME}/.local/share/icons/hicolor/scalable/apps"
ICONS_STAMP = f"{HOME}/.cache/rofi-monogram.stamp"
ICONS_MARKER = "<!-- rofi-monogram -->"
ICON_ROOTS = ["/usr/share/icons", f"{HOME}/.local/share/icons", f"{HOME}/.icons",
              "/usr/share/pixmaps", "/var/lib/flatpak/exports/share/icons",
              f"{HOME}/.local/share/flatpak/exports/share/icons"]
APP_DIRS = ["/usr/share/applications", "/usr/local/share/applications",
            f"{HOME}/.local/share/applications", "/var/lib/flatpak/exports/share/applications",
            f"{HOME}/.local/share/flatpak/exports/share/applications"]
ICON_EXTS = (".png", ".svg", ".svgz", ".xpm")


def is_ours(path):
    try:
        with open(path, "r", errors="ignore") as f:
            return f.read(64).startswith(ICONS_MARKER)
    except OSError:
        return False


def real_icon_names():
    """Names of all icons that really exist (ours excluded)."""
    names = set()
    for root in ICON_ROOTS:
        for dirpath, _dirs, files in os.walk(root):
            for fn in files:
                base, ext = os.path.splitext(fn)
                if ext in ICON_EXTS and not (dirpath == ICONS_OUT and is_ours(os.path.join(dirpath, fn))):
                    names.add(base)
    return names


def wanted():
    """{icon name: label} for desktop entries and open windows."""
    out = {}
    for d in APP_DIRS:
        for path in glob.glob(f"{d}/*.desktop"):
            cp = configparser.RawConfigParser(strict=False, interpolation=None)
            cp.optionxform = str
            try:
                cp.read(path, encoding="utf-8")
                e = cp["Desktop Entry"]
            except (configparser.Error, KeyError, UnicodeDecodeError):
                continue
            icon, name = e.get("Icon", "").strip(), e.get("Name", "").strip()
            if icon and not icon.startswith("/") and e.get("NoDisplay", "").lower() != "true":
                out.setdefault(icon, name or icon)
    try:
        clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True,
                                            text=True, timeout=2).stdout or "[]")
    except (OSError, ValueError, subprocess.SubprocessError):
        clients = []
    for c in clients:
        cls = c.get("class", "").strip()
        if cls:
            out.setdefault(cls, cls)
            out.setdefault(cls.lower(), cls)
    return out


def icon_colors():
    text = open(COLORS).read()

    def get(key, default):
        m = re.search(rf"\b{key}:\s*(#[0-9a-fA-F]{{6}})", text)
        return m.group(1) if m else default
    return get("bg-solid", "#1a1a1a"), get("accent", "#cccccc"), get("fg", "#f0f0f0")


def svg(letter, bg, accent, fg):
    return (f'{ICONS_MARKER}\n<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" '
            f'height="64"><rect x="2" y="2" width="60" height="60" fill="{bg}" stroke="{accent}" '
            f'stroke-width="4"/><text x="32" y="33" text-anchor="middle" dominant-baseline="central" '
            f'font-family="JetBrainsMono Nerd Font, monospace" font-weight="700" font-size="34" '
            f'fill="{fg}">{letter}</text></svg>\n')


def make_icons(force=False):
    want = wanted()
    stamp = hashlib.sha1(json.dumps([sorted(want.items()), os.path.getmtime(COLORS)]).encode()).hexdigest()
    if not force and os.path.exists(ICONS_STAMP) and open(ICONS_STAMP).read() == stamp:
        return

    have = real_icon_names()
    bg, accent, fg = icon_colors()
    os.makedirs(ICONS_OUT, exist_ok=True)
    keep = set()
    for name, label in want.items():
        if name in have or "/" in name:
            continue
        letter = next((ch for ch in label if ch.isalnum()), "?").upper()
        path = f"{ICONS_OUT}/{name}.svg"
        if os.path.exists(path) and not is_ours(path):
            continue   # someone else's file, leave it alone
        keep.add(path)
        content = svg(letter, bg, accent, fg)
        if not os.path.exists(path) or open(path).read() != content:
            with open(path, "w") as f:
                f.write(content)
    # drop our tiles that are no longer needed (app gone, or a real icon appeared)
    for path in glob.glob(f"{ICONS_OUT}/*.svg"):
        if path not in keep and is_ours(path):
            os.remove(path)
    os.makedirs(os.path.dirname(ICONS_STAMP), exist_ok=True)
    with open(ICONS_STAMP, "w") as f:
        f.write(stamp)
