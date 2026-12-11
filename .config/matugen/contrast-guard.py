#!/usr/bin/env python3
"""Raise any generated text color that is too dim against its background, in place.

Usage: contrast-guard.py kitty FILE | rofi FILE

Matugen's tones keep the right hue but not always enough contrast once a color is lightened or
darkened for the terminal palette. This lifts only the colors that fall short, by raising their
OKLab lightness while keeping hue (and as much chroma as still fits in sRGB), so the result
reads well for any wallpaper. Colors that already pass are left exactly as they are.
Standard library only.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from colorlib import at_lightness, contrast, hex_to_oklab  # noqa: E402

# kitty: key -> minimum contrast against `background`
KITTY = {"foreground": 13, "color15": 13, "color7": 9, "url_color": 7, "color8": 4.5,
         **{f"color{i}": 7 for i in range(1, 7)}, **{f"color{i}": 9 for i in range(9, 15)}}
# rofi: key -> minimum contrast against `bg-solid`
ROFI = {"fg": 13, "fg-dim": 7.5}


def lift(color, bg, target):
    """Least-lightened version of `color` that reaches `target` contrast on `bg`."""
    if contrast(color, bg) >= target:
        return color
    L = hex_to_oklab(color)[0]
    while L < 1.0:
        L += 0.01
        cand = at_lightness(color, L)
        if contrast(cand, bg) >= target:
            return cand
    return "#ffffff"


def process(path, targets, bg_key, pattern):
    text = open(path).read()
    vals = {m.group("key"): m.group("val") for m in re.finditer(pattern, text, re.M)}
    bg = vals.get(bg_key)
    if not bg:
        sys.exit(f"contrast-guard: no {bg_key} in {path}")
    changed = 0
    for key, target in targets.items():
        # kitty files may define a key twice (generated, then the greyscale override): last wins
        hits = [m for m in re.finditer(pattern, text, re.M) if m.group("key") == key]
        if not hits:
            continue
        m = hits[-1]
        new = lift(m.group("val"), bg, target)
        if new != m.group("val"):
            text = text[:m.start("val")] + new + text[m.end("val"):]
            changed += 1
    open(path, "w").write(text)
    return changed


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("kitty", "rofi"):
        sys.exit(__doc__)
    kind, path = sys.argv[1:]
    if kind == "kitty":
        process(path, KITTY, "background", r"^(?P<key>\w+)\s+(?P<val>#[0-9a-fA-F]{6})\s*$")
    else:
        process(path, ROFI, "bg-solid", r"^\s*(?P<key>[\w-]+):\s*(?P<val>#[0-9a-fA-F]{6});")


if __name__ == "__main__":
    main()
