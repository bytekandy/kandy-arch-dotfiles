#!/usr/bin/env python3
"""Choose the UI accent color for a generated palette.

Reads matugen's JSON (`matugen --dry-run -j hex ...`) on stdin and prints a JSON object with
`accent`, `accent_stripped` and `on_accent`, ready for `matugen --import-json-string`.

Dark themes normally use a very light, pastel tone of the source color, so a red wallpaper ends up
rose-pink. Instead take the deepest version of the wallpaper's own hue that is still readable:
  - at least MIN_UI:1 against the surface (borders, cursor, tabs), and
  - at least MIN_TEXT:1 for text drawn on top of it (selected rows), using dark or white text.
The lightness is searched in small steps (OKLab), so the result is as deep as those limits allow
instead of snapping to one of matugen's coarse tones.
Greyscale palettes keep a light accent, since a mid grey looks dull rather than deep.
(In matugen's monochrome scheme the `palettes` stay tinted while the `colors` roles are grey,
so greyscale is judged from the roles.)
Standard library only.
"""
import colorsys
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from colorlib import at_lightness, contrast, hex_to_rgb  # noqa: E402

MIN_UI = 3.0     # accent against the surface
MIN_TEXT = 4.5   # text on the accent
LIGHT_TEXT = "#ffffff"


def saturation(h):
    r, g, b = (c / 255 for c in hex_to_rgb(h))
    return colorsys.rgb_to_hls(r, g, b)[2]


def main():
    data = json.load(sys.stdin)
    surface = data["colors"]["surface"]["default"]["color"]
    palette = data["palettes"]["primary"]

    def best_text(accent):
        d, l = contrast(accent, surface), contrast(accent, LIGHT_TEXT)
        return (surface, d) if d >= l else (LIGHT_TEXT, l)

    if saturation(data["colors"]["primary"]["default"]["color"]) < 0.08:
        accent = data["palettes"]["neutral"]["80"]["color"]
    else:
        base = palette["50"]["color"]   # carries the hue and chroma
        accent = palette["90"]["color"]
        step = 0
        while step < 140:               # OKLab lightness 0.30 .. 1.00 in steps of 0.005
            cand = at_lightness(base, 0.30 + step * 0.005)
            if contrast(cand, surface) >= MIN_UI and best_text(cand)[1] >= MIN_TEXT:
                accent = cand
                break
            step += 1
    on_accent, _ = best_text(accent)
    print(json.dumps({"accent": accent, "accent_stripped": accent[1:], "on_accent": on_accent}))


if __name__ == "__main__":
    main()
