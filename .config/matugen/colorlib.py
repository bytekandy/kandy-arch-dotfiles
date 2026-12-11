"""Small shared color toolbox for the matugen helper scripts (sRGB <-> OKLab, WCAG contrast).

The helper scripts add this folder to sys.path themselves, because they run with `python3 -I`.
Standard library only.
"""
import math


def _lin(c):
    c /= 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _unlin(c):
    c = min(1.0, max(0.0, c))
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def hex_to_rgb(h):
    return int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)


def luminance(h):
    r, g, b = (_lin(c) for c in hex_to_rgb(h))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    x, y = sorted((luminance(a), luminance(b)), reverse=True)
    return (x + 0.05) / (y + 0.05)


def rgb_to_oklab(r, g, b):
    r, g, b = _lin(r), _lin(g), _lin(b)
    l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def hex_to_oklab(h):
    return rgb_to_oklab(*hex_to_rgb(h))


def oklab_to_hex(L, a, b):
    """-> (hex, in_srgb_gamut)"""
    l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
    rgb = (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
           -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
           -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    ok = all(-0.002 <= c <= 1.002 for c in rgb)
    return "#%02x%02x%02x" % tuple(round(_unlin(c) * 255) for c in rgb), ok


def at_lightness(color, L):
    """`color` moved to OKLab lightness L, keeping hue and as much chroma as fits sRGB."""
    _, a, b = hex_to_oklab(color)
    scale = 1.0
    while scale > 0:
        cand, ok = oklab_to_hex(L, a * scale, b * scale)
        if ok:
            return cand
        scale -= 0.05
    return oklab_to_hex(L, 0, 0)[0]
