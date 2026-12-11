#!/usr/bin/env python3
"""Print the dominant *colorful* color of an image as #rrggbb.

matugen's own extractor ranks colors by chroma and by how rare they are, so it picks tiny vivid
patches or near-black tints instead of the color you actually see (skin on a dark painting, ...).
This weighs every pixel by its chroma instead: area times colorfulness squared, in OKLCH, ignoring
near-black and near-white pixels.

Prints nothing and exits 1 for greyscale images (callers use a monochrome scheme then).
Standard library only; decoding is done by ffmpeg.
"""
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from colorlib import oklab_to_hex, rgb_to_oklab  # noqa: E402

W, H = 480, 270   # analysis resolution; large and un-blurred so thin glyphs and fine detail survive
MAX_L = 0.95
# (min lightness, min chroma) tried in order. The strict pass ignores near-black pixels, which are
# usually just a tinted background; the relaxed pass only runs when that finds no color at all,
# so a wallpaper that is entirely dark navy or dark brown still gets its color.
PASSES = [(0.22, 0.04), (0.05, 0.03)]
MIN_SHARE = 0.02   # share of colorful pixels among the lit ones below which the image counts as greyscale
MIN_LIT = 0.001    # share of the image that must be lit at all
BINS = 24


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: dominant-color.py IMAGE")
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", sys.argv[1], "-vf", f"scale={W}:{H}:flags=neighbor",
         "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
        capture_output=True, check=True).stdout

    pixels = [rgb_to_oklab(*raw[i:i + 3]) for i in range(0, len(raw) - 2, 3)]
    total = len(pixels)

    colorful = []
    for min_l, min_c in PASSES:
        bins = [0.0] * BINS
        colorful = []   # (L, a, b, C, bin)
        lit = 0
        for L, a, b in pixels:
            if not (min_l <= L <= MAX_L):
                continue
            lit += 1
            C = math.hypot(a, b)
            if C < min_c:
                continue
            h = math.atan2(b, a) % (2 * math.pi)
            k = int(h / (2 * math.pi) * BINS) % BINS
            bins[k] += C * C   # squared: vivid colors count for more than washed-out ones
            colorful.append((L, a, b, C, k))
        if lit / total >= MIN_LIT and colorful and len(colorful) / lit >= MIN_SHARE:
            break
    else:
        sys.exit(1)

    # Smooth over neighbouring hues so a hue sitting on a bin edge is not split in two
    smooth = [bins[(k - 1) % BINS] * 0.5 + bins[k] + bins[(k + 1) % BINS] * 0.5 for k in range(BINS)]
    best = max(range(BINS), key=smooth.__getitem__)

    # Average the most vivid 10% of the winning hue, so a muddy mix of shades of that hue
    # (dark road next to a red car) does not drag the result away from the color you see.
    group = [c for c in colorful if min((c[4] - best) % BINS, (best - c[4]) % BINS) <= 1]
    group.sort(key=lambda c: -c[3])
    group = group[:max(1, len(group) // 10)]
    sw = sum(c[3] for c in group)
    sL = sum(c[0] * c[3] for c in group)
    sa = sum(c[1] * c[3] for c in group)
    sb = sum(c[2] * c[3] for c in group)
    print(oklab_to_hex(sL / sw, sa / sw, sb / sw)[0])


if __name__ == "__main__":
    main()
