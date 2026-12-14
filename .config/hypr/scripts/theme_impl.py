"""Implementation behind the `theme` command (see `theme --help` for the full usage).

Kept out of the thin `theme` entry script on purpose: this module is heavy (the palette pipeline,
the pickers, the stress test) and only the subcommands that need it import it, so a hot, frequent,
cheap call like `theme icons` (run by rofi/launch.sh on every rofi launch) never pays to parse it.
Once imported it is bytecode-cached (__pycache__), so repeated calls that DO need it (apply, menu,
check) are cheap too after the first.
"""
import colorsys
import concurrent.futures as cf
import fcntl
import functools
import glob
import hashlib
import json
import math
import multiprocessing
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from theme_icons import make_icons  # noqa: E402

HOME = os.path.expanduser("~")
CONFIG = f"{HOME}/.config"
WALL_DIR = os.environ.get("WALLPAPER_DIR", f"{HOME}/Pictures/Wallpapers")
DEFAULT_WALLPAPER = os.environ.get("DEFAULT_WALLPAPER", f"{WALL_DIR}/ascii/vagabond-eye.png")
EXT = (".jpg", ".jpeg", ".png", ".webp")
LOOSE = "general"                   # theme name of images lying directly in the wallpaper folder
CACHE_FILE = f"{HOME}/.cache/current_wallpaper"
THEME_FILE = f"{HOME}/.cache/current_theme"           # a theme name, or "all"
LAST_DIR = f"{HOME}/.cache/wallpaper-last"            # the last wallpaper used in each theme
STATE = os.path.join(os.environ.get("XDG_STATE_HOME", f"{HOME}/.local/state"), "wallpapers")   # favorites, recent, sort
THUMBS = os.environ.get("WALLPAPER_THUMBS", f"{HOME}/.cache/wallpaper-thumbs")
MATUGEN_DIR = f"{CONFIG}/matugen"
MATUGEN_CONFIG = f"{MATUGEN_DIR}/config.toml"
OVERRIDES = f"{MATUGEN_DIR}/overrides"
ANSI_GREYSCALE = f"{MATUGEN_DIR}/ansi-greyscale.conf"
KITTY_DIR = f"{CONFIG}/kitty"
ROFI_COLORS = f"{CONFIG}/rofi/colors.rasi"
ROFI_WALLPAPER = f"{CONFIG}/rofi/wallpaper.rasi"
NEUTRAL = "#808080"                 # source color of a greyscale image
MONOCHROME = "scheme-monochrome"
PALETTE_VERSION = "p1"              # bump when the palette steps change, it invalidates the cached palettes


class ThemeError(Exception):
    pass


# ---------------------------------------------------------------- reporting

def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def log(msg):
    """The journal: journalctl --user -t theme"""
    if shutil.which("logger"):
        subprocess.run(["logger", "-t", "theme", "--", msg])


def notify(title, body, urgent=False):
    if shutil.which("notify-send"):
        subprocess.run(["notify-send", "-h", "string:x-dunst-stack-tag:theme", *(["-u", "critical"] if urgent else []),
                        "--", title, body])


def warn(msg, title="Theme", urgent=False):
    """Something went wrong but we carry on: journal, stderr and a notification."""
    log(msg)
    print(f"theme: {msg}", file=sys.stderr)
    notify(title, msg, urgent)


def die(msg):
    warn(msg, urgent=True)
    sys.exit(1)


# ---------------------------------------------------------------- colors (sRGB <-> OKLab, WCAG contrast)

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


@functools.lru_cache(maxsize=1 << 18)   # every pixel of a wallpaper goes through this, and most pixels repeat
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


# ---------------------------------------------------------------- the source color of an image

W, H = 480, 270   # analysis resolution; large and un-blurred so thin glyphs and fine detail survive
MAX_L = 0.95
# (min lightness, min chroma) tried in order. The strict pass ignores near-black pixels, which are
# usually just a tinted background; the relaxed pass only runs when that finds no color at all,
# so a wallpaper that is entirely dark navy or dark brown still gets its color.
PASSES = [(0.22, 0.04), (0.05, 0.03)]
MIN_SHARE = 0.02   # share of colorful pixels among the lit ones below which the image counts as greyscale
MIN_LIT = 0.001    # share of the image that must be lit at all
BINS = 24


def dominant_color(img):
    """The dominant *colorful* color of an image as #rrggbb, None for a greyscale image.

    matugen's own extractor ranks colors by chroma and by how rare they are, so it picks tiny vivid
    patches or near-black tints instead of the color you actually see (skin on a dark painting, ...).
    This weighs every pixel by its chroma instead: area times colorfulness squared, in OKLCH, ignoring
    near-black and near-white pixels. Raises ThemeError when the image cannot be decoded.
    """
    r = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", img, "-vf", f"scale={W}:{H}:flags=neighbor",
         "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True)
    if r.returncode or not r.stdout:
        raise ThemeError(f"ffmpeg could not read {os.path.basename(img)}: "
                         f"{(r.stderr.decode(errors='replace').strip().splitlines() or ['no output'])[-1]}")
    raw = r.stdout

    # per distinct color: lab values, chroma and hue bin, so a pixel is only a lookup
    info = {}
    pixels = []
    for px in zip(raw[0::3], raw[1::3], raw[2::3]):
        v = info.get(px)
        if v is None:
            L, a, b = rgb_to_oklab(*px)
            C = math.hypot(a, b)
            h = math.atan2(b, a) % (2 * math.pi)
            v = info[px] = (L, a, b, C, int(h / (2 * math.pi) * BINS) % BINS)
        pixels.append(v)
    total = len(pixels)

    colorful = []
    for min_l, min_c in PASSES:
        bins = [0.0] * BINS
        colorful = []   # (L, a, b, C, bin)
        lit = 0
        for v in pixels:
            if not (min_l <= v[0] <= MAX_L):
                continue
            lit += 1
            C = v[3]
            if C < min_c:
                continue
            bins[v[4]] += C * C   # squared: vivid colors count for more than washed-out ones
            colorful.append(v)
        if lit / total >= MIN_LIT and colorful and len(colorful) / lit >= MIN_SHARE:
            break
    else:
        return None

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
    return oklab_to_hex(sL / sw, sa / sw, sb / sw)[0]


# ---------------------------------------------------------------- the accent

MIN_UI = 3.0     # accent against the surface
MIN_TEXT = 4.5   # text on the accent
LIGHT_TEXT = "#ffffff"


def saturation(h):
    r, g, b = (c / 255 for c in hex_to_rgb(h))
    return colorsys.rgb_to_hls(r, g, b)[2]


def accent_for(data):
    """The UI accent for matugen's palette JSON (`matugen --dry-run -j hex ...`): a dict with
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
    """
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
    return {"accent": accent, "accent_stripped": accent[1:], "on_accent": on_accent}


# ---------------------------------------------------------------- the palette of an image

def overrides_of(name):
    """SOURCE, SCHEME, MODE and CONTRAST from ~/.config/matugen/overrides/<name>.conf (shell style assignments)."""
    path = f"{OVERRIDES}/{name}.conf"
    found = {}
    if os.path.exists(path):
        for m in re.finditer(r"""^\s*(SOURCE|SCHEME|MODE|CONTRAST)=(?:"([^"]*)"|'([^']*)'|([^\s#]*))""",
                             open(path).read(), re.M):
            found[m.group(1)] = next(g for g in m.groups()[1:] if g is not None)
    return found


def make_palette(img):
    """Everything decided about an image, nothing applied. Raises ThemeError.

    -> {source, scheme, mode, contrast, mono, why, failed, accent (dict), matugen (palette json text)}
    `why` says where the source color came from; `failed` is set when the colors of the image could
    not be read and the grey fallback was used instead.
    """
    name = os.path.splitext(os.path.basename(img))[0]
    o = overrides_of(name)
    source, scheme = o.get("SOURCE", ""), o.get("SCHEME", "")
    mode, contrast_level = o.get("MODE", "dark"), o.get("CONTRAST", "0")
    why, failed = "source color from the override file" if source else "", False
    if not source:
        try:
            source = dominant_color(img)
            why = f"dominant color {source}"
        except ThemeError as e:
            source, failed = None, True
            why = f"the colors could not be read ({e})"
        if source is None:      # greyscale, or unreadable: a neutral grey with the monochrome scheme
            source, scheme = NEUTRAL, scheme or MONOCHROME
            why = why if failed else "greyscale image, no color to pick"
    scheme = scheme or "scheme-fidelity"
    text = run(["matugen", "--dry-run", "-t", scheme, "-m", mode, "--contrast", contrast_level,
                "-j", "hex", "color", "hex", source]).stdout
    try:
        data = json.loads(text)
        accent = accent_for(data)
    except (ValueError, KeyError) as e:
        raise ThemeError(f"could not compute the accent color for {os.path.basename(img)}: {e!r}")
    return {"source": source, "scheme": scheme, "mode": mode, "contrast": contrast_level,
            "mono": scheme == MONOCHROME, "why": why, "failed": failed, "accent": accent, "colors": data["colors"],
            "name": name}


def palette_line(pal):
    """The five colors for the picker tiles: "<bg> <accent> <fg> <secondary> <tertiary> <color|mono>"."""
    c = pal["colors"]
    pick = lambda k: c[k]["default"]["color"]
    return " ".join([pick("surface"), pal["accent"]["accent"], pick("on_surface"), pick("secondary"),
                     pick("tertiary"), "mono" if pal["mono"] else "color"])


# ---------------------------------------------------------------- generated files: contrast guard
# Raise any generated text color that is too dim against its background, in place. Matugen's tones keep the
# right hue but not always enough contrast once a color is lightened or darkened for the terminal palette.
# This lifts only the colors that fall short, by raising their OKLab lightness while keeping hue (and as much
# chroma as still fits in sRGB). Colors that already pass are left exactly as they are.
# kitty: key -> minimum contrast against `background`
KITTY = {"foreground": 13, "color15": 13, "color7": 9, "url_color": 7, "color8": 4.5,
         **{f"color{i}": 7 for i in range(1, 7)}, **{f"color{i}": 9 for i in range(9, 15)}}
# rofi: key -> minimum contrast against `bg-solid`
ROFI = {"fg": 13, "fg-dim": 7.5}
GUARD_KITTY_PATTERN = r"^(?P<key>\w+)\s+(?P<val>#[0-9a-fA-F]{6})\s*$"
GUARD_ROFI_PATTERN = r"^\s*(?P<key>[\w-]+):\s*(?P<val>#[0-9a-fA-F]{6});"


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


def guard(kind, path):
    """kind is "kitty" or "rofi"; returns how many colors were lifted"""
    targets, bg_key, pattern = ((KITTY, "background", GUARD_KITTY_PATTERN) if kind == "kitty"
                                else (ROFI, "bg-solid", GUARD_ROFI_PATTERN))
    text = open(path).read()
    vals = {m.group("key"): m.group("val") for m in re.finditer(pattern, text, re.M)}
    bg = vals.get(bg_key)
    if not bg:
        raise ThemeError(f"contrast guard: no {bg_key} in {path}")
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


# ---------------------------------------------------------------- generated files: shared helpers

def rgb_list(h):
    return [int(h[i:i + 2], 16) for i in (1, 3, 5)]


def hexc(v):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(x))) for x in v)


def mix(a, b, t):
    return hexc([p + (q - p) * t for p, q in zip(rgb_list(a), rgb_list(b))])


def rgba(h, a):
    r, g, b = rgb_list(h)
    return f"rgba({r}, {g}, {b}, {a:.2f})"


def write(path, text, only_ours=False):
    """only_ours: a hand written file (no marker) is left alone, never overwritten."""
    if only_ours and os.path.exists(path):
        cur = open(path).read()
        if cur.strip() and MARK not in cur:
            print(f"theme: leaving hand written {path} alone", file=sys.stderr)
            return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


# ---------------------------------------------------------------- generated files: tmux, btop, yazi, nvim
# From the terminal's final color theme (the generated one after the contrast guard, or a pinned per-wallpaper one):
#   tmux/theme.conf  btop/themes/matugen.theme  yazi/flavors/matugen.yazi/flavor.toml  nvim/lua/matugen_palette.lua
# Because everything derives from the terminal theme, these tools always match kitty and inherit its contrast
# guarantees. yazi already uses the terminal's ANSI colors for most things, so its flavor only sets the accent
# driven parts.

def tmux(c):
    return f'''# Generated by hypr/scripts/theme from kitty's current-theme.conf. Do not edit.
set -g status-style "bg=default,fg={c['fg']}"
set -g status-left "#[fg={c['on']},bg={c['acc']},bold] #S #[bg=default] "
set -g status-right "#[fg={c['dim']}] %d-%m-%Y #[fg={c['on']},bg={c['acc']},bold] %H:%M "
setw -g window-status-format "#[fg={c['dim']},bg=default] #I:#W "
setw -g window-status-current-format "#[fg={c['on']},bg={c['acc']},bold] #I:#W "
set -g pane-border-style fg="{c['line']}"
set -g pane-active-border-style fg="{c['acc']}"
set -g message-style "fg={c['on']},bg={c['acc']},bold"
set -g message-command-style "fg={c['on']},bg={c['acc']},bold"
set -g mode-style "fg={c['on']},bg={c['acc']}"
'''


def btop(c):
    def grad(name, lo, hi, mid=None):
        return (f'theme[{name}_start]="{lo}"\ntheme[{name}_mid]="{mid or mix(lo, hi, 0.5)}"\n'
                f'theme[{name}_end]="{hi}"\n')
    t = f'''# Generated by hypr/scripts/theme from kitty's current-theme.conf. Do not edit.
theme[main_bg]="#00"
theme[main_fg]="{c['fg']}"
theme[title]="{c['fg']}"
theme[hi_fg]="{c['acc']}"
theme[selected_bg]="{c['acc']}"
theme[selected_fg]="{c['on']}"
theme[inactive_fg]="{c['mute']}"
theme[graph_text]="{c['fg']}"
theme[meter_bg]="{c['line']}"
theme[proc_misc]="{c['acc']}"
theme[cpu_box]="{c['c12']}"
theme[mem_box]="{c['c10']}"
theme[net_box]="{c['c13']}"
theme[proc_box]="{c['c9']}"
theme[div_line]="{c['line']}"
'''
    t += grad("temp", c["c10"], c["c9"], c["c3"])
    t += grad("cpu", c["c10"], c["c9"], c["c3"])
    t += grad("free", c["c2"], c["c10"])
    t += grad("cached", c["c6"], c["c14"])
    t += grad("available", c["c3"], c["c11"])
    t += grad("used", c["c1"], c["c9"])
    t += grad("download", c["c4"], c["c12"])
    t += grad("upload", c["c5"], c["c13"])
    return t


def yazi(c):
    return f'''# Generated by hypr/scripts/theme from kitty's current-theme.conf. Do not edit.
# Only the accent driven parts: everything else uses the terminal's ANSI colors, which already follow the theme.
[mgr]
cwd = {{ fg = "{c['acc']}" }}
find_keyword = {{ fg = "{c['c11']}", bold = true, italic = true, underline = true }}
find_position = {{ fg = "{c['c13']}", bold = true, italic = true }}
marker_copied = {{ fg = "{c['c10']}", bg = "{c['c10']}" }}
marker_cut = {{ fg = "{c['c9']}", bg = "{c['c9']}" }}
marker_marked = {{ fg = "{c['c14']}", bg = "{c['c14']}" }}
marker_selected = {{ fg = "{c['c11']}", bg = "{c['c11']}" }}
count_copied = {{ fg = "{c['bg']}", bg = "{c['c10']}" }}
count_cut = {{ fg = "{c['bg']}", bg = "{c['c9']}" }}
count_selected = {{ fg = "{c['bg']}", bg = "{c['c11']}" }}
border_style = {{ fg = "{c['line']}" }}

[indicator]
current = {{ fg = "{c['on']}", bg = "{c['acc']}" }}
parent = {{ fg = "{c['fg']}", bg = "{c['line']}" }}
preview = {{ underline = true }}

[tabs]
active = {{ fg = "{c['on']}", bg = "{c['acc']}", bold = true }}
inactive = {{ fg = "{c['fg']}", bg = "{c['line']}" }}

[mode]
normal_main = {{ fg = "{c['on']}", bg = "{c['acc']}", bold = true }}
normal_alt = {{ fg = "{c['acc']}", bg = "{c['line']}" }}
select_main = {{ fg = "{c['bg']}", bg = "{c['c11']}", bold = true }}
select_alt = {{ fg = "{c['c11']}", bg = "{c['line']}" }}
unset_main = {{ fg = "{c['bg']}", bg = "{c['c13']}", bold = true }}
unset_alt = {{ fg = "{c['c13']}", bg = "{c['line']}" }}

[status]
progress_label = {{ fg = "{c['fg']}", bold = true }}
progress_normal = {{ fg = "{c['acc']}", bg = "{c['line']}" }}
progress_error = {{ fg = "{c['c9']}", bg = "{c['line']}" }}
perm_type = {{ fg = "{c['c12']}" }}
perm_read = {{ fg = "{c['c11']}" }}
perm_write = {{ fg = "{c['c9']}" }}
perm_exec = {{ fg = "{c['c10']}" }}
perm_sep = {{ fg = "{c['mute']}" }}

[which]
border = {{ fg = "{c['acc']}" }}
cand = {{ fg = "{c['c14']}" }}
rest = {{ fg = "{c['mute']}" }}
desc = {{ fg = "{c['c13']}" }}
separator_style = {{ fg = "{c['mute']}" }}

[input]
border = {{ fg = "{c['acc']}" }}
selected = {{ fg = "{c['on']}", bg = "{c['acc']}" }}

[confirm]
border = {{ fg = "{c['acc']}" }}
title = {{ fg = "{c['acc']}" }}

[pick]
border = {{ fg = "{c['acc']}" }}
active = {{ fg = "{c['acc']}", bold = true }}

[cmp]
border = {{ fg = "{c['acc']}" }}
active = {{ fg = "{c['on']}", bg = "{c['acc']}" }}

[tasks]
border = {{ fg = "{c['acc']}" }}
hovered = {{ fg = "{c['acc']}", bold = true }}

[help]
hovered = {{ fg = "{c['on']}", bg = "{c['acc']}", bold = true }}
on = {{ fg = "{c['c13']}" }}
run = {{ fg = "{c['c14']}" }}
desc = {{ fg = "{c['mute']}" }}
'''


def nvim(c):
    sel = mix(c["bg"], c["acc"], 0.22)
    raised = mix(c["bg"], c["fg"], 0.09)
    curline = mix(c["bg"], c["fg"], 0.05)
    rows = [("bg", c["bg"]), ("fg", c["fg"]), ("dim", c["dim"]), ("mute", c["mute"]), ("acc", c["acc"]),
            ("on", c["on"]), ("line", c["line"]), ("sel", sel), ("raised", raised), ("curline", curline),
            ("red", c["c9"]), ("green", c["c10"]), ("yellow", c["c11"]), ("blue", c["c12"]),
            ("magenta", c["c13"]), ("cyan", c["c14"])]
    body = "".join(f'    {k} = "{v}",\n' for k, v in rows)
    return f"-- Generated by hypr/scripts/theme from kitty's current-theme.conf. Do not edit.\nreturn {{\n{body}}}\n"


def term_load(path):
    d = {}
    for line in open(path):
        m = re.match(r"^(\w+)\s+(#[0-9a-fA-F]{6})\s*$", line)
        if m:
            d[m.group(1)] = m.group(2).lower()
    return d


def write_terminal_tools(theme_path, out):
    d = term_load(theme_path)
    need = ["background", "foreground", "active_tab_background", "active_tab_foreground"]
    if any(k not in d for k in need):
        raise ThemeError(f"{theme_path} lacks one of {need}")
    c = {
        "bg": d["background"], "fg": d["foreground"],
        "acc": d["active_tab_background"], "on": d["active_tab_foreground"],
        "dim": d.get("color7", d["foreground"]),
        "mute": d.get("color8", d.get("color7", d["foreground"])),
        # a subtle line/track color: the theme's own inactive border, else a hair above the background
        "line": d.get("inactive_border_color") or d.get("color0") or mix(d["background"], d["foreground"], 0.2),
    }
    for i in range(1, 16):
        c[f"c{i}"] = d.get(f"color{i}", d["foreground"])
    write(f"{out}/tmux/theme.conf", tmux(c))
    write(f"{out}/btop/themes/matugen.theme", btop(c))
    write(f"{out}/yazi/flavors/matugen.yazi/flavor.toml", yazi(c))
    write(f"{out}/nvim/lua/matugen_palette.lua", nvim(c))


# ---------------------------------------------------------------- generated files: waybar, GTK, Qt, Zen
# From the launcher's final (contrast guarded) colors in rofi/colors.rasi:
#   waybar/colors.css  gtk-3.0/gtk.css  gtk-4.0/gtk.css  qt5ct|qt6ct/colors/matugen.conf (+ qtNct.conf if missing)
#   <zen profile>/chrome/userChrome.css  userContent.css  user.js   (Zen reads them at startup, so restart it)
# gtk.css files are only written when they are empty or already ours (marker line), so a hand written gtk.css
# is never overwritten. The Zen profile comes from installs.ini, or $ZEN_PROFILE.
MARK = "/* matugen-managed */"

# Bar blocks are see-through on purpose (the user asked for roughly 40-60%).
WAYBAR_ALPHA = 0.55
WAYBAR_HOVER_ALPHA = 0.75
BLOCK_LIFT = 0.08  # how far the block tone moves from the surface toward the text color


def waybar(c):
    block = mix(c["bg-solid"], c["fg"], BLOCK_LIFT)
    return f'''/* Generated by hypr/scripts/theme. Do not edit. */
@define-color bg {rgba(c["bg-solid"], WAYBAR_ALPHA)};
@define-color bg_solid {c["bg-solid"]};
@define-color bg_alt {rgba(c["bg-alt"], WAYBAR_HOVER_ALPHA)};
@define-color block_solid {block};
@define-color block {rgba(block, WAYBAR_ALPHA)};
@define-color fg {c["fg"]};
@define-color fg_dim {c["fg-dim"]};
@define-color accent {c["accent"]};
@define-color on_accent {c["on-accent"]};
@define-color outline {c["outline"]};
@define-color urgent {c["urgent"]};
@define-color on_urgent {c["on-urgent"]};
'''


def gtk(c):
    names = {
        # GTK 3 (and GTK 4) Adwaita named colors
        "theme_bg_color": c["bg-solid"], "theme_fg_color": c["fg"],
        "theme_base_color": c["sunken"], "theme_text_color": c["fg"],
        "theme_selected_bg_color": c["accent"], "theme_selected_fg_color": c["on-accent"],
        "theme_unfocused_bg_color": c["bg-solid"], "theme_unfocused_fg_color": c["fg-dim"],
        "theme_unfocused_base_color": c["sunken"], "theme_unfocused_text_color": c["fg-dim"],
        "theme_unfocused_selected_bg_color": c["accent"], "theme_unfocused_selected_fg_color": c["on-accent"],
        "insensitive_bg_color": c["raised"], "insensitive_fg_color": c["fg-dim"],
        "insensitive_base_color": c["sunken"],
        "borders": c["outline"], "unfocused_borders": c["outline"],
        "warning_color": c["urgent"], "error_color": c["urgent"], "success_color": c["fg"],
        "link_color": c["fg"], "link_visited_color": c["fg-dim"],
        "content_view_bg": c["sunken"],
        # libadwaita / GTK 4
        "accent_color": c["accent"], "accent_bg_color": c["accent"], "accent_fg_color": c["on-accent"],
        "destructive_color": c["urgent"], "destructive_bg_color": c["urgent"], "destructive_fg_color": c["on-urgent"],
        "window_bg_color": c["bg-solid"], "window_fg_color": c["fg"],
        "view_bg_color": c["sunken"], "view_fg_color": c["fg"],
        "headerbar_bg_color": c["raised"], "headerbar_fg_color": c["fg"],
        "headerbar_border_color": c["outline"], "headerbar_backdrop_color": c["bg-solid"],
        "card_bg_color": c["raised"], "card_fg_color": c["fg"],
        "dialog_bg_color": c["raised"], "dialog_fg_color": c["fg"],
        "popover_bg_color": c["raised"], "popover_fg_color": c["fg"],
        "sidebar_bg_color": c["bg-solid"], "sidebar_fg_color": c["fg"],
        "sidebar_backdrop_color": c["bg-solid"], "sidebar_border_color": c["outline"],
        "secondary_sidebar_bg_color": c["bg-solid"], "secondary_sidebar_fg_color": c["fg"],
        "shade_color": "rgba(0, 0, 0, 0.36)", "scrollbar_outline_color": c["bg-solid"],
    }
    body = "".join(f"@define-color {k} {v};\n" for k, v in names.items())
    return f"/* Generated by hypr/scripts/theme. Do not edit. */\n{body}"


# Sharp corners everywhere except things that are round by meaning. User CSS outranks the theme, so a
# plain * wins over adw-gtk3 and libadwaita; the later, more specific rules put the round ones back.
GTK_SHARP = """
* { border-radius: 0; }
radio, radio:checked, check radio, switch, switch slider, scale slider, scale fill, scale trough,
spinner, progressbar trough.circular { border-radius: 9999px; }
window, window.background, decoration, .csd, .csd decoration { border-radius: 0; }
"""


def gtk_css(c):
    # Inlined (no @import): GTK's relative @import of a sibling file proved unreliable.
    return (f"{MARK}\n/* Colors follow the wallpaper; this file is regenerated, so keep your own tweaks elsewhere. */\n"
            + gtk(c).split("\n", 1)[1] + GTK_SHARP)


def qt(c):
    def q(h):
        return "#ff" + h[1:]
    win, text, base = c["bg-solid"], c["fg"], c["sunken"]
    dis = c["fg-dim"]
    button = c["raised"]
    light = mix(button, "#ffffff", 0.18)
    mid_l = mix(button, "#ffffff", 0.09)
    dark = mix(win, "#000000", 0.40)
    mid = mix(win, "#000000", 0.20)
    active = [text, button, light, mid_l, dark, mid, text, c["on-accent"], text, base, win, "#000000",
              c["accent"], c["on-accent"], text, dis, c["raised"], "#000000", c["raised"], text, dis]
    inactive = list(active)
    disabled = list(active)
    for i in (0, 6, 8):
        disabled[i] = dis
    disabled[12] = mix(win, c["accent"], 0.5)
    row = lambda cols: ", ".join(q(x) for x in cols)
    return (f"[ColorScheme]\nactive_colors={row(active)}\ninactive_colors={row(inactive)}\n"
            f"disabled_colors={row(disabled)}\n")


def zen_vars(c):
    """One set of variables shared by the browser UI and Zen's own pages (about:*, new tab)."""
    v = {
        "--zen-primary-color": c["accent"],
        "--zen-branding-dark": c["bg-solid"],
        "--zen-colors-primary": c["raised"],
        "--zen-colors-secondary": mix(c["bg-solid"], c["accent"], 0.30),
        "--zen-colors-tertiary": c["sunken"],
        "--zen-colors-border": c["outline"],
        "--zen-colors-primary-foreground": c["fg"],
        "--zen-main-browser-background": c["bg-solid"],
        "--zen-main-browser-background-toolbar": c["bg-solid"],
        "--zen-dialog-background": c["raised"],
        "--zen-border-radius": "0px",
        "--zen-native-inner-radius": "0px",
        "--urlbar-icon-border-radius": "6px",
        "--arrowpanel-menuitem-border-radius": "0px",
        "--border-radius-small": "0px",
        "--border-radius-medium": "0px",
        "--border-radius-large": "0px",
        "--toolbarbutton-border-radius": "6px",   # buttons keep Zen's own shape
        "--button-border-radius": "6px",
        "--tab-border-radius": "0px",
        "--urlbar-margin-inline": "0px",
        "--arrowpanel-border-radius": "0px",
        "--panel-border-radius": "0px",
        "--toolbar-bgcolor": c["bg-solid"],
        "--toolbar-color": c["fg"],
        "--toolbar-field-background-color": c["sunken"],
        "--toolbar-field-color": c["fg"],
        "--toolbar-field-focus-background-color": c["sunken"],
        "--toolbar-field-focus-color": c["fg"],
        "--toolbar-field-border-color": c["outline"],
        "--tab-selected-bgcolor": c["raised"],
        "--tab-selected-textcolor": c["fg"],
        "--tab-selected-color": c["fg"],
        "--lwt-text-color": c["fg"],
        "--lwt-accent-color": c["bg-solid"],
        "--urlbar-box-bgcolor": c["sunken"],
        "--urlbar-box-hover-bgcolor": c["raised"],
        "--urlbar-box-focus-bgcolor": c["sunken"],
        "--urlbar-box-text-color": c["fg"],
        "--arrowpanel-background": c["raised"],
        "--arrowpanel-color": c["fg"],
        "--arrowpanel-border-color": c["outline"],
        "--panel-background": c["raised"],
        "--panel-color": c["fg"],
        "--panel-border-color": c["outline"],
        "--sidebar-background-color": c["bg-solid"],
        "--sidebar-text-color": c["fg"],
        "--sidebar-border-color": c["outline"],
        "--focus-outline-color": c["accent"],
        "--button-primary-bgcolor": c["accent"],
        "--button-primary-color": c["on-accent"],
        "--button-primary-hover-bgcolor": mix(c["accent"], c["fg"], 0.15),
        "--button-primary-active-bgcolor": mix(c["accent"], c["fg"], 0.25),
        "--link-color": c["fg"],
        "--link-color-hover": c["accent"],
    }
    return "".join(f"    {k}: {x} !important;\n" for k, x in v.items())


def zen_chrome(c):
    return f"""{MARK}
/* Generated by hypr/scripts/theme. Do not edit. Restart Zen after a wallpaper change. */
:root, :root[zen-workspace-id], #main-window {{
{zen_vars(c)}}}

/* flat, sharp UI like the rest of the desktop */
#urlbar, #urlbar *, #urlbar-background, .urlbarView, .urlbarView *, .urlbarView-row,
.zen-workspace-tabs-section *:not(toolbarbutton):not(.toolbarbutton-icon):not(.tab-close-button),
.tabbrowser-tab *:not(toolbarbutton):not(.toolbarbutton-icon):not(.tab-close-button),
.zen-sidebar-notification-container *:not(toolbarbutton):not(.toolbarbutton-icon),
.zen-sidebar-panel *:not(toolbarbutton):not(.toolbarbutton-icon),
.tabbrowser-tab > .tab-stack > .tab-background, menupopup, panel, .panel-arrowcontent,
.zen-current-workspace-indicator, #zen-appcontent-wrapper,
#tabbrowser-tabpanels, .browserSidebarContainer {{
    border-radius: 0 !important;
}}
/* buttons keep their original shape */
toolbarbutton, .toolbarbutton-1, .toolbarbutton-icon, .tab-close-button,
#zen-sidebar-top-buttons toolbarbutton, #zen-sidebar-foot-buttons toolbarbutton,
#urlbar toolbarbutton, #urlbar .urlbar-page-action, #urlbar .urlbar-icon-wrapper {{
    border-radius: var(--toolbarbutton-border-radius) !important;
}}
#urlbar-background {{ border: 1px solid {c["outline"]} !important; box-shadow: none !important; }}
#urlbar[focused] > #urlbar-background {{ border-color: {c["accent"]} !important; }}
.tabbrowser-tab[selected] > .tab-stack > .tab-background {{
    background: {c["raised"]} !important;
    box-shadow: inset 2px 0 0 {c["accent"]} !important;
}}
::selection {{ background: {c["accent"]}; color: {c["on-accent"]}; }}
"""


def zen_content(c):
    return f"""{MARK}
/* Generated by hypr/scripts/theme. Do not edit. */
@-moz-document url-prefix("about:"), url-prefix("chrome:"), url-prefix("moz-extension:") {{
    :root {{
        --in-content-page-bg: {c["bg-solid"]} !important;
        --in-content-page-color: {c["fg"]} !important;
        --in-content-box-background: {c["raised"]} !important;
        --in-content-box-background-hover: {mix(c["raised"], c["fg"], 0.06)} !important;
        --in-content-box-border-color: {c["outline"]} !important;
        --in-content-text-color: {c["fg"]} !important;
        --in-content-deemphasized-text: {c["fg-dim"]} !important;
        --in-content-primary-button-background: {c["accent"]} !important;
        --in-content-primary-button-text-color: {c["on-accent"]} !important;
        --in-content-accent-color: {c["accent"]} !important;
        --in-content-link-color: {c["fg"]} !important;
        --in-content-border-color: {c["outline"]} !important;
        --in-content-table-background: {c["raised"]} !important;
        --newtab-background-color: {c["bg-solid"]} !important;
        --newtab-background-color-secondary: {c["raised"]} !important;
        --newtab-text-primary-color: {c["fg"]} !important;
        --newtab-primary-action-background: {c["accent"]} !important;
        --newtab-element-hover-color: {mix(c["raised"], c["fg"], 0.06)} !important;
        --newtab-border-color: {c["outline"]} !important;
        --in-content-button-background: {c["raised"]} !important;
        --in-content-button-background-hover: {mix(c["raised"], c["fg"], 0.08)} !important;
        --in-content-button-background-active: {mix(c["raised"], c["fg"], 0.14)} !important;
        --in-content-button-text-color: {c["fg"]} !important;
        --in-content-field-background: {c["sunken"]} !important;
        --in-content-field-border-color: {c["outline"]} !important;
        --background-color-box: {c["raised"]} !important;
        --background-color-box-info: {c["raised"]} !important;
        --button-background-color: {c["raised"]} !important;
        --button-background-color-hover: {mix(c["raised"], c["fg"], 0.08)} !important;
        --button-background-color-active: {mix(c["raised"], c["fg"], 0.14)} !important;
        --button-text-color: {c["fg"]} !important;
        --input-background-color: {c["sunken"]} !important;
        --input-text-color: {c["fg"]} !important;
        --input-border-color: {c["outline"]} !important;
        --border-color: {c["outline"]} !important;
        --background-color-canvas: {c["bg-solid"]} !important;
        --text-color: {c["fg"]} !important;
        --border-radius-small: 0 !important;
        --border-radius-medium: 0 !important;
        --border-radius-large: 0 !important;
        --button-border-radius: 4px !important;
    }}
}}
"""


ZEN_USER_JS = f"""{MARK}
// Lets Zen load chrome/userChrome.css and chrome/userContent.css.
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("widget.use-xdg-desktop-portal.file-picker", 1);
"""


def desk_load(src):
    d = {}
    for m in re.finditer(r"^\s*([\w-]+):\s*(#[0-9a-fA-F]{6})([0-9a-fA-F]{2})?;", open(src).read(), re.M):
        d[m.group(1)] = (m.group(2).lower(), int(m.group(3), 16) / 255 if m.group(3) else 1.0)
    return d


def desk_palette(src):
    d = desk_load(src)
    need = ["bg-solid", "bg-alt", "fg", "fg-dim", "accent", "on-accent", "outline", "urgent", "on-urgent"]
    miss = [k for k in need if k not in d]
    if miss:
        raise ThemeError(f"{src} lacks {miss}")
    c = {k: d[k][0] for k in need}
    c["bg_alpha"] = d.get("bg", (c["bg-solid"], 0.85))[1]
    c["alt_alpha"] = d["bg-alt"][1]
    # panels the way they look over the bar/launcher background, as opaque colors for apps
    c["raised"] = mix(c["bg-solid"], c["bg-alt"], 0.9)
    c["sunken"] = mix(c["bg-solid"], "#000000", 0.25)
    return c


def qt_conf(n, out):
    return (f"[Appearance]\ncolor_scheme_path={out}/qt{n}ct/colors/matugen.conf\ncustom_palette=true\n"
            f"icon_theme=Papirus-Dark\nstandard_dialogs=default\nstyle=Fusion\n")


def zen_profile(sandbox_out=None):
    env = os.environ.get("ZEN_PROFILE")
    if env:
        return env
    if sandbox_out:  # sandboxed run (the check): never touch the real profile
        return f"{sandbox_out}/zen-profile"
    ini = f"{HOME}/.config/zen/installs.ini"
    if not os.path.exists(ini):
        return None
    m = re.search(r"^Default=(.+)$", open(ini).read(), re.M)
    path = m and f"{HOME}/.config/zen/{m.group(1).strip()}"
    return path if path and os.path.isdir(path) else None


def write_desktop_tools(colors_path, out, sandbox=False):
    c = desk_palette(colors_path)
    write(f"{out}/waybar/colors.css", waybar(c))
    for v in ("3.0", "4.0"):
        write(f"{out}/gtk-{v}/gtk.css", gtk_css(c), only_ours=True)
    for n in (5, 6):
        write(f"{out}/qt{n}ct/colors/matugen.conf", qt(c))
        if not os.path.exists(f"{out}/qt{n}ct/qt{n}ct.conf"):
            write(f"{out}/qt{n}ct/qt{n}ct.conf", qt_conf(n, out))
    prof = zen_profile(out if sandbox else None)
    if prof:
        write(f"{prof}/chrome/userChrome.css", zen_chrome(c), only_ours=True)
        write(f"{prof}/chrome/userContent.css", zen_content(c), only_ours=True)
        write(f"{prof}/user.js", ZEN_USER_JS, only_ours=True)




# ---------------------------------------------------------------- wallpapers and themes

def read_lines(path):
    try:
        return [l.rstrip("\n") for l in open(path) if l.strip()]
    except OSError:
        return []


def all_wallpapers():
    """All wallpapers, sorted. Subfolders count, hidden files and folders (like .old) do not."""
    found = []
    for root, dirs, files in os.walk(WALL_DIR, followlinks=True):
        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
        found += [os.path.join(root, f) for f in sorted(files) if not f.startswith(".") and f.lower().endswith(EXT)]
    return sorted(found)


def theme_of(path):
    rel = os.path.relpath(path, WALL_DIR)
    return rel.split(os.sep)[0] if os.sep in rel else LOOSE


def theme_wallpapers(theme, everything=None):
    everything = all_wallpapers() if everything is None else everything
    return everything if theme == "all" else [f for f in everything if theme_of(f) == theme]


def current_theme(everything=None):
    """The current theme, "all" when none is set or its folder is gone."""
    t = (read_lines(THEME_FILE) or ["all"])[0]
    if t != "all" and not theme_wallpapers(t, everything):
        t = "all"
    return t


# ---------------------------------------------------------------- applying a wallpaper

def apply(wall, mode):
    """Paint `wall` and re-theme everything from it. `mode` is next, random, restore, theme or path."""
    # 1. Paint. The daemon can still be starting at login, so wait for it.
    for _ in range(50):
        if subprocess.run(["awww", "query"], capture_output=True).returncode == 0:
            break
        time.sleep(0.2)
    if mode == "restore":
        paint = ["--transition-type", "none"]
    else:
        paint = ["--transition-type", random.choice("fade wipe wave grow center outer left right top bottom".split()),
                 "--transition-angle", str(random.randrange(360)), "--transition-step", "90"]
    if subprocess.run(["awww", "img", wall, *paint]).returncode:
        die("awww failed")

    os.makedirs(os.path.dirname(CACHE_FILE), exist_ok=True)
    open(CACHE_FILE, "w").write(wall + "\n")
    if mode != "restore":
        # remember it for its theme, and in the recent list the picker shows first
        os.makedirs(LAST_DIR, exist_ok=True)
        os.makedirs(STATE, exist_ok=True)
        open(f"{LAST_DIR}/{theme_of(wall)}", "w").write(wall + "\n")
        recent = [r for r in read_lines(f"{STATE}/recent") if r != wall] + [wall]
        open(f"{STATE}/recent.tmp", "w").write("".join(r + "\n" for r in recent[-20:]))
        os.replace(f"{STATE}/recent.tmp", f"{STATE}/recent")
    if mode == "restore":
        return      # login only repaints: the generated colors from last time are still on disk

    # 2. Palette: the source color, the scheme, the accent.
    name = os.path.splitext(os.path.basename(wall))[0]
    try:
        pal = make_palette(wall)
    except ThemeError as e:
        die(str(e))
    if pal["failed"]:
        warn(f"{name}: using the monochrome scheme, {pal['why']}")
    else:
        log(f"{name}: {pal['scheme']}, source {pal['source']}: {pal['why']}")
    cmd = ["matugen", "-c", MATUGEN_CONFIG, "-t", pal["scheme"], "-m", pal["mode"], "--contrast", pal["contrast"],
           "--import-json-string", json.dumps(pal["accent"]), "color", "hex", pal["source"]]
    m = run(cmd)
    if m.returncode:
        print(m.stdout + m.stderr, file=sys.stderr)
        die(f"matugen failed for {os.path.basename(wall)}")

    generated = f"{KITTY_DIR}/themes/.generated.conf"
    # The monochrome scheme also greys out the ANSI hues, so give kitty a fixed muted set instead
    if pal["mono"] and os.path.exists(ANSI_GREYSCALE):
        with open(generated, "a") as f:
            f.write(open(ANSI_GREYSCALE).read())

    def step(label, fn):
        try:
            fn()
        except (ThemeError, OSError, subprocess.SubprocessError) as e:
            warn(f"{label} failed: {e}")

    # Lift any text color that is too dim for the background (guarantees readability)
    step("contrast guard (kitty)", lambda: guard("kitty", generated))
    step("contrast guard (rofi)", lambda: guard("rofi", ROFI_COLORS))
    run(["dunstctl", "reload"])                    # notifications pick up the new drop-in colors
    step("icons", make_icons)                      # icon tiles use the accent color

    # 3. kitty: a pinned theme for this wallpaper wins over the generated one
    src = f"{KITTY_DIR}/themes/{name}.conf"
    if not os.path.exists(src):
        src = generated
    if os.path.exists(src):
        shutil.copyfile(src, f"{KITTY_DIR}/current-theme.conf")
        run(["pkill", "-USR1", "-x", "kitty"])

    # 4. tmux, btop, yazi and nvim follow the terminal theme (including a pinned one)
    step("terminal tools", lambda: write_terminal_tools(f"{KITTY_DIR}/current-theme.conf", CONFIG))
    run(["tmux", "source-file", "-q", f"{CONFIG}/tmux/theme.conf"])
    run(["pkill", "-USR2", "-x", "btop"])

    # 5. waybar, GTK, Qt and Zen follow the launcher colors
    step("desktop tools", lambda: write_desktop_tools(ROFI_COLORS, CONFIG))
    run(["pkill", "-USR2", "-x", "waybar"])
    # Running GTK apps only re-read gtk.css when the theme setting changes, so bounce it.
    # Only with adw-gtk3, the theme that honors the generated named colors.
    gtk_theme = run(["gsettings", "get", "org.gnome.desktop.interface", "gtk-theme"]).stdout.strip().strip("'")
    if gtk_theme.startswith("adw-gtk3"):
        run(["gsettings", "set", "org.gnome.desktop.interface", "gtk-theme", "Adwaita"])
        run(["gsettings", "set", "org.gnome.desktop.interface", "gtk-theme", gtk_theme])


def set_theme(name):
    """Switch theme without painting; returns the wallpaper to use (the last one used in it, else its first)."""
    if name == "all":
        open(THEME_FILE, "w").write("all\n")
        notify("Theme", "all wallpapers")
        return None
    files = theme_wallpapers(name)
    if not files:
        die(f"no wallpapers in theme: {name}")
    open(THEME_FILE, "w").write(name + "\n")
    last = (read_lines(f"{LAST_DIR}/{name}") or [""])[0]
    return last if os.path.isfile(last) else files[0]


def cli_apply(args):
    """theme [IMAGE | --next | --random | --restore | --theme NAME]"""
    # One run at a time, so mashing the keybind cannot interleave two themes
    lock = open(f"{os.environ.get('XDG_RUNTIME_DIR', '/tmp')}/theme.lock", "w")
    for _ in range(100):
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except OSError:
            time.sleep(0.1)
    else:
        die("another theme change is stuck")

    mode, target = "next", ""
    if args:
        a = args[0]
        if a == "--next":
            pass
        elif a == "--random":
            mode = "random"
        elif a == "--restore":
            mode = "restore"
        elif a == "--theme":
            mode, target = "theme", (args[1] if len(args) > 1 else "")
            if not target:
                die("--theme needs a name")
        elif a.startswith("-"):
            die(f"unknown option: {a}")
        else:
            mode, target = "path", a

    current = (read_lines(CACHE_FILE) or [""])[0]
    wall = ""
    if mode == "theme":
        wall = set_theme(target)
        if wall is None:
            return
    elif mode == "path":
        wall = os.path.realpath(target)
    elif mode == "restore":
        wall = current
        if not os.path.isfile(wall):
            wall = DEFAULT_WALLPAPER
            if not os.path.isfile(wall):
                wall = (all_wallpapers() or [""])[0]
    elif mode == "random":
        files = theme_wallpapers(current_theme())
        wall = random.choice(files) if files else ""
    else:
        files = theme_wallpapers(current_theme())
        if not files:
            die(f"no images found in {WALL_DIR}")
        # nothing remembered: start from the default rather than the first file
        if not os.path.isfile(current) and os.path.isfile(DEFAULT_WALLPAPER):
            current = DEFAULT_WALLPAPER
        idx = files.index(current) if current in files else -1
        wall = files[(idx + 1) % len(files)]
    if not wall or not os.path.isfile(wall):
        die("no wallpaper to use" if mode != "path" else f"no such file: {target}")
    apply(wall, mode)


# ---------------------------------------------------------------- thumbnails and rows for the pickers

SIZE = 254          # thumbnail edge; rofi shows icons in a square box
BAR = 14            # height of the swatch strip
VERSION = f"v6{PALETTE_VERSION}"
RECENT_SHOWN = 5
FALLBACK_PALETTE = "#222222 #888888 #dddddd #888888 #888888 color"   # drawn when no palette could be made, never cached


def key_for(*parts):
    return hashlib.sha1(" ".join(str(p) for p in (VERSION, *parts)).encode()).hexdigest()[:20]


def ffmpeg(args, out):
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", *args, out], capture_output=True)
    if r.returncode and os.path.exists(out):
        os.remove(out)


def mtime(path):
    try:
        return int(os.stat(path).st_mtime)
    except OSError:
        return 0


def image_size(img):
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                        "stream=width,height", "-of", "csv=p=0", img], capture_output=True, text=True)
    try:
        w, h = (int(x) for x in r.stdout.strip().split(",")[:2])
        return max(w, 1), max(h, 1)
    except ValueError:
        return SIZE, SIZE


def thumb_paths(img):
    name = os.path.splitext(os.path.basename(img))[0]
    key = key_for(img, mtime(img), mtime(f"{OVERRIDES}/{name}.conf"), mtime(ANSI_GREYSCALE), mtime(MATUGEN_CONFIG))
    return f"{THUMBS}/{key}.png", f"{THUMBS}/{key}.pal"


def palette_job(img):
    """(palette line, why, failed) for one image. Runs in a worker process, so it only returns plain values."""
    try:
        pal = make_palette(img)
    except ThemeError as e:
        return None, str(e), True
    return palette_line(pal), pal["why"], pal["failed"]


def ensure_palettes(images):
    """Compute the palette of every image that has none cached yet, in parallel. -> {image: reason} for the failures."""
    todo = [i for i in images if not (os.path.getsize(thumb_paths(i)[1]) if os.path.exists(thumb_paths(i)[1]) else 0)]
    failures = {}
    if not todo:
        return failures
    ctx = multiprocessing.get_context("fork")
    with cf.ProcessPoolExecutor(min(4, len(todo)), mp_context=ctx) as ex:
        for img, (line, why, failed) in zip(todo, ex.map(palette_job, todo)):
            if line is None:
                failures[img] = why
            else:
                if failed:
                    failures[img] = why      # a grey stand-in was drawn, the reason is worth saying but it is still cached
                with open(thumb_paths(img)[1], "w") as f:
                    f.write(line + "\n")
    return failures


def wall_thumb(img, failed=False):
    png, pal = thumb_paths(img)
    if not os.path.exists(png) or (failed and not os.path.exists(pal)):
        pal_text = (read_lines(pal) or [FALLBACK_PALETTE])[0]
        colors = pal_text.split()
        # picture at its real aspect ratio, the palette strip right under it, the pair centered
        w, h = image_size(img)
        gap, strip = 6, BAR - 2
        fit = min(SIZE / w, (SIZE - gap - strip) / h)
        w2, h2 = max(5, round(w * fit)), max(1, round(h * fit))
        x0, y0 = (SIZE - w2) // 2, (SIZE - (h2 + gap + strip)) // 2
        step = w2 // 5
        backing = (f"drawbox=x={x0 - 1}:y={y0 + h2 + gap - 1}:w={w2 + 2}:h={strip + 2}"
                   ":color=0x000000@1:t=fill:replace=1,")
        boxes = backing + ",".join(
            f"drawbox=x={x0 + i * step}:y={y0 + h2 + gap}:w={step if i < 4 else w2 - 4 * step}:h={strip}"
            f":color=0x{c[1:]}@1:t=fill:replace=1" for i, c in enumerate(colors[:5]))
        vf = (f"format=rgba,scale={w2}:{h2},pad={SIZE}:{SIZE}:{x0}:{y0}:color=black@0,{boxes}")
        ffmpeg(["-i", img, "-frames:v", "1", "-vf", vf], png)
    return png, pal


def collage_thumb(images):
    key = key_for("collage", *[f"{i}:{mtime(i)}" for i in images[:4]])
    png = f"{THUMBS}/{key}.png"
    if os.path.exists(png) and os.path.getsize(png):
        return png
    imgs = images[:4]
    n = len(imgs)
    half = SIZE // 2
    if n == 1:
        ffmpeg(["-i", imgs[0], "-frames:v", "1", "-vf",
                f"scale={SIZE}:{SIZE}:force_original_aspect_ratio=increase,crop={SIZE}:{SIZE}"], png)
    elif n == 2:
        args = [x for i in imgs for x in ("-i", i)]
        fc = (f"[0:v]scale={half}:{SIZE}:force_original_aspect_ratio=increase,crop={half}:{SIZE}[a];"
              f"[1:v]scale={half}:{SIZE}:force_original_aspect_ratio=increase,crop={half}:{SIZE}[b];[a][b]hstack")
        ffmpeg([*args, "-filter_complex", fc, "-frames:v", "1"], png)
    else:
        imgs = (imgs + imgs)[:4]
        args = [x for i in imgs for x in ("-i", i)]
        parts = "".join(f"[{k}:v]scale={half}:{half}:force_original_aspect_ratio=increase,crop={half}:{half}[v{k}];"
                        for k in range(4))
        fc = parts + "[v0][v1][v2][v3]xstack=inputs=4:layout=0_0|w0_0|0_h0|w0_h0"
        ffmpeg([*args, "-filter_complex", fc, "-frames:v", "1"], png)
    return png


def hue_key(pal_file):
    parts = (read_lines(pal_file) or [""])[0].split()
    if len(parts) < 6 or parts[5] == "mono":
        return (1, 0.0)   # greyscale ones go last
    r, g, b = (int(parts[1][i:i + 2], 16) / 255 for i in (1, 3, 5))
    return (0, colorsys.rgb_to_hsv(r, g, b)[0])


def themes_list(everything):
    grouped = {}
    for f in everything:
        grouped.setdefault(theme_of(f), []).append(f)
    return dict(sorted(grouped.items()))


def wallpaper_rows(theme, sort):
    """-> (rows, refs, problems). rows are (label, thumbnail), refs the wallpaper behind each row,
    problems {image: reason} for wallpapers whose palette could not be made (or was a grey stand-in)."""
    everything = all_wallpapers()
    files = theme_wallpapers(theme, everything)
    os.makedirs(THUMBS, exist_ok=True)
    problems = ensure_palettes(everything)       # this theme first matters little: all of it is cached for next time
    with cf.ThreadPoolExecutor(4) as ex:
        made = dict(zip(files, ex.map(lambda f: wall_thumb(f, f in problems), files)))
        list(ex.map(lambda f: wall_thumb(f, f in problems), [f for f in everything if f not in made]))
    cur = (read_lines(CACHE_FILE) or [""])[0]
    favs = set(read_lines(f"{STATE}/favorites"))
    recent = [r for r in reversed(read_lines(f"{STATE}/recent")) if r in files and r not in favs and r != cur]
    recent = list(dict.fromkeys(recent))[:RECENT_SHOWN]

    def order(f):
        if f in favs:
            group = 0
        elif f in recent:
            group = 1
        else:
            group = 2
        if group == 1:
            sub = recent.index(f)
        elif sort == "hue":
            sub = hue_key(made[f][1])
        else:
            sub = f.lower()
        return (group, sub)

    rows, refs = [], []
    for f in sorted(files, key=order):
        rel = os.path.relpath(f, WALL_DIR)
        label = os.path.basename(os.path.splitext(rel)[0])   # the folder is the theme, shown in the header
        pal = (read_lines(made[f][1]) or [""])[0].split()
        mono = len(pal) >= 6 and pal[5] == "mono"
        mark = ("● " if f == cur else "") + ("★ " if f in favs else "")
        rows.append((f"{mark}{label}" + ("  (mono)" if mono else ""), made[f][0]))
        refs.append(f)
    # drop thumbnails of images that are gone or changed
    keep = set()
    for f in everything:
        for p in thumb_paths(f):
            keep.add(os.path.basename(p))
    grouped = themes_list(everything)
    for files_of in grouped.values():
        keep.add(os.path.basename(collage_thumb(files_of)))
    if grouped:
        keep.add(os.path.basename(collage_thumb([v[0] for v in grouped.values()])))
    for name in os.listdir(THUMBS):
        if name not in keep:
            try:
                os.remove(f"{THUMBS}/{name}")
            except OSError:
                pass
    return rows, refs, problems


def theme_rows():
    everything = all_wallpapers()
    grouped = themes_list(everything)
    os.makedirs(THUMBS, exist_ok=True)
    cur_theme = (read_lines(THEME_FILE) or ["all"])[0]
    if cur_theme != "all" and cur_theme not in grouped:
        cur_theme = "all"
    entries = [("all", everything)] + list(grouped.items())
    # a collage of a few pictures from different folders for "all"
    firsts = [v[0] for v in grouped.values()]
    rows, refs = [], []
    for name, files in entries:
        thumb = collage_thumb(firsts if name == "all" else files)
        mark = "● " if name == cur_theme else ""
        rows.append((f"{mark}{name}  ·  {len(files)}", thumb))
        refs.append(name)
    return rows, refs, cur_theme


# ---------------------------------------------------------------- the pickers (rofi)

def rofi_strip(rows, mesg, sel, search, extra=()):
    """The strip of thumbnails. -> (rofi's exit code, the chosen row number or None)"""
    args = ["rofi", "-dmenu"]
    if search:      # the same strip again, with the search bar
        args += ["-theme-str", "mainbox { children: [ inputbar, message, listview ]; }"]
    else:
        args += ["-kb-custom-4", "slash"]
    args += ["-i", "-format", "i", "-theme", ROFI_WALLPAPER, "-p", "", "-mesg", mesg, "-selected-row", str(sel),
             "-kb-row-left", "Control+Page_Up,Alt+h", "-kb-row-right", "Control+Page_Down,Alt+l",
             "-kb-mode-next", "Control+Tab", "-kb-mode-previous", "Control+ISO_Left_Tab", *extra]
    feed = "".join(f"{label}\0icon\x1f{thumb}\n" for label, thumb in rows).encode()
    r = subprocess.run(args, input=feed, capture_output=True)
    out = r.stdout.decode().strip()
    return r.returncode, int(out) if out.isdigit() else None


def menu_themes():
    rows, refs, cur = theme_rows()
    sel, search = refs.index(cur) if cur in refs else 0, False
    while True:
        code, choice = rofi_strip(rows, f"Themes  ·  Enter apply  ·  / search  ·  {len(refs) - 1} folders", sel, search)
        if code == 13 and not search:
            search = True
            if choice is not None:
                sel = choice
            continue
        if code == 0 and choice is not None:
            set_theme(refs[choice])     # then the wallpaper strip for it
            return menu_wallpapers()
        return


def menu_wallpapers():
    theme = current_theme()
    sort_file = f"{STATE}/sort"
    os.makedirs(STATE, exist_ok=True)
    want, search = None, False
    while True:
        sort = (read_lines(sort_file) or ["name"])[0]
        rows, refs, problems = wallpaper_rows(theme, sort)
        if problems:        # a wallpaper still shows up, with a grey stand-in, but say why
            report_problems(problems)
        if not rows:
            notify("Wallpapers", f"No images found for theme {theme}")
            sys.exit(1)
        # keep the selection on the same picture after a favorite or sort change, else start on the current one
        current = (read_lines(CACHE_FILE) or [""])[0]
        sel = refs.index(want) if want in refs else (refs.index(current) if current in refs else 0)
        code, choice = rofi_strip(
            rows, f"{theme}  ·  {len(rows)}  ·  Enter apply  ·  / search  ·  Alt+M star  ·  Alt+O sort: {sort}  ·  Alt+R random",
            sel, search, extra=("-kb-custom-1", "Alt+r", "-kb-custom-2", "Alt+m", "-kb-custom-3", "Alt+o"))
        picked = refs[choice] if choice is not None and choice < len(refs) else None
        # relaunch through the `theme` entry point, not this module: theme_impl.py has no shebang
        # and isn't executable (it's meant to be imported, so `theme icons` stays fast to parse).
        me = [os.path.join(os.path.dirname(os.path.abspath(__file__)), "theme")]
        if code == 0:
            if picked:      # detached, so the picker closes at once while the theme is being applied
                subprocess.Popen([*me, picked], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        if code == 10:
            subprocess.Popen([*me, "--random"], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        if code == 11:      # star or unstar
            if not picked:
                return
            favs_path = f"{STATE}/favorites"
            favs = read_lines(favs_path)
            favs = [f for f in favs if f != picked] if picked in favs else favs + [picked]
            with open(favs_path, "w") as f:
                f.write("".join(x + "\n" for x in favs))
            want = picked
        elif code == 13:
            if search:
                return
            search, want = True, picked
        elif code == 12:
            with open(sort_file, "w") as f:
                f.write("hue\n" if sort == "name" else "name\n")
            want = picked
        else:
            return


def report_problems(problems):
    """Palettes that could not be made: one line each in the journal, one notification for all."""
    for img, why in problems.items():
        log(f"picker: {os.path.basename(img)}: {why}")
    first_img, first_why = next(iter(problems.items()))
    extra = f" (+{len(problems) - 1} more)" if len(problems) > 1 else ""
    notify("Wallpapers", f"No palette for {os.path.basename(first_img)}: {first_why}{extra}")


# ---------------------------------------------------------------- swatches and the stress test

def cli_swatches(img):
    try:
        print(palette_line(make_palette(img)))
    except ThemeError as e:
        sys.exit(f"theme swatches: {e}")


def hsv_hex(h, s, v):
    r, g, b = colorsys.hsv_to_rgb(h / 360, s, v)
    return "%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255))


def hue_of(hexc):
    r, g, b = (int(hexc[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return colorsys.rgb_to_hsv(r, g, b)[0] * 360


def hue_diff(a, b):
    d = abs(a - b) % 360
    return min(d, 360 - d)


def ff(args):
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + args, check=True)


def make_synthetic(d):
    """Write test images into d; returns {filename: expected hue or None}."""
    expected = {}
    box = "drawbox=x=700:y=280:w=520:h=520:color=0x{c}:t=fill"
    for h in range(0, 360, 30):
        for bgname, bg in (("dark", "101014"), ("light", "e8e4dc")):
            for sat, sname in ((0.75, "vivid"), (0.35, "muted")):
                c = hsv_hex(h, sat, 0.85 if bgname == "dark" else 0.7)
                n = f"hue{h:03d}_{bgname}_{sname}.png"
                ff(["-f", "lavfi", "-i", f"color=c=0x{bg}:s=1920x1080,{box.format(c=c)}", "-frames:v", "1", f"{d}/{n}"])
                expected[n] = h
    for n, c in (("red", "d02020"), ("green", "20a040"), ("blue", "2040d0"), ("yellow", "e8d020"),
                 ("navy", "0a1030"), ("white", "ffffff"), ("black", "000000"), ("grey", "808080"),
                 ("warmwhite", "f4ede0"), ("pastelpink", "f8c8d8"), ("neon", "39ff14"), ("darkbrown", "2a1a10")):
        ff(["-f", "lavfi", "-i", f"color=c=0x{c}:s=1920x1080", "-frames:v", "1", f"{d}/solid_{n}.png"])
    extra = {
        "sunset.png": "gradients=s=1920x1080:c0=0xff5e3a:c1=0x2b1055:x0=0:y0=0:x1=0:y1=1080",
        "sky.jpg": "gradients=s=1920x1080:c0=0x0b3d91:c1=0x9fd3ff:x0=0:y0=0:x1=0:y1=1080",
        "noise_grey.png": "nullsrc=s=1920x1080,geq=random(1)*255:128:128",
        "noise_rgb.png": "nullsrc=s=1920x1080,geq=random(1)*255:random(2)*255:random(3)*255",
        "tiny_red.png": "color=c=0xd02020:s=8x8",
        "huge_blue.png": "color=c=0x2040d0:s=5120x2880",
        "alpha_green.png": "color=c=0x00000000:s=1920x1080,format=rgba,drawbox=x=800:y=400:w=300:h=300:color=0x20a040@1:t=fill",
        "sample.webp": "color=c=0x101014:s=1920x1080,drawbox=x=700:y=280:w=520:h=520:color=0xd05020:t=fill",
        "sample.jpg": "color=c=0x101014:s=1920x1080,drawbox=x=700:y=280:w=520:h=520:color=0x8030d0:t=fill",
        "tiny_accent_on_dark.png": "color=c=0x1a1030:s=1920x1080,drawbox=x=900:y=500:w=60:h=60:color=0xffa000:t=fill",
    }
    for n, src in extra.items():
        ff(["-f", "lavfi", "-i", src, "-frames:v", "1", f"{d}/{n}"])
    return expected


def sandbox_config(out):
    """The real matugen config, with outputs redirected into `out` and no hooks."""
    text = open(MATUGEN_CONFIG).read()
    text = text.replace("~/.config/rofi/colors.rasi", f"{out}/rofi.rasi")
    text = text.replace("~/.config/kitty/themes/.generated.conf", f"{out}/kitty.conf")
    text = text.replace("~/.config/hypr/lua/colors.lua", f"{out}/hypr.lua")
    text = text.replace("~/.config/dunst/dunstrc.d/90-matugen.conf", f"{out}/dunst.conf")
    text = text.replace("~/.config/hypr/hyprlock-colors.conf", f"{out}/hyprlock.conf")
    text = re.sub(r"^post_hook.*\n", "", text, flags=re.M)
    path = f"{out}/config.toml"
    open(path, "w").write(text)
    return path


def run_pipeline(img, out, cfg):
    """The palette steps of apply(), into `out` instead of the live files. -> (source, scheme, accent) or an error text."""
    try:
        pal = make_palette(img)
    except ThemeError as e:
        return str(e)
    for f in ("rofi.rasi", "kitty.conf", "hypr.lua", "dunst.conf", "hyprlock.conf"):
        if os.path.exists(f"{out}/{f}"):
            os.remove(f"{out}/{f}")
    m = run(["matugen", "-c", cfg, "-t", pal["scheme"], "-m", pal["mode"], "--contrast", pal["contrast"],
             "--import-json-string", json.dumps(pal["accent"]), "color", "hex", pal["source"]])
    if m.returncode:
        return "matugen failed: " + m.stderr.strip()[-80:]
    if pal["mono"]:
        with open(f"{out}/kitty.conf", "a") as f:
            f.write(open(ANSI_GREYSCALE).read())
    try:
        guard("kitty", f"{out}/kitty.conf")
        guard("rofi", f"{out}/rofi.rasi")
        write_terminal_tools(f"{out}/kitty.conf", f"{out}/tools")
        write_desktop_tools(f"{out}/rofi.rasi", f"{out}/tools", sandbox=True)
    except (ThemeError, OSError) as e:
        return f"{e}"
    return pal["source"], pal["scheme"], pal["accent"]


def blend(top, alpha, under):
    t = [int(top[i:i + 2], 16) for i in (1, 3, 5)]
    u = [int(under[i:i + 2], 16) for i in (1, 3, 5)]
    return "#%02x%02x%02x" % tuple(round(a * alpha + b * (1 - alpha)) for a, b in zip(t, u))


def check_one(out, source, scheme, acc, expected_hue):
    problems = []
    k = open(f"{out}/kitty.conf").read()
    d = dict(re.findall(r"^(\w+)\s+(#[0-9a-f]{6})", k, re.M))
    bg = d["background"]

    def need(label, fg, back, minimum):
        c = contrast(fg, back)
        if c < minimum:
            problems.append(f"{label} {c:.1f} < {minimum} ({fg} on {back})")

    need("foreground", d["foreground"], bg, 13)
    need("color15", d["color15"], bg, 13)
    need("color7", d["color7"], bg, 9)
    need("color8", d["color8"], bg, 4.5)
    need("url", d["url_color"], bg, 7)
    for i in range(1, 7):
        need(f"color{i}", d[f"color{i}"], bg, 7)
        need(f"color{i + 8}", d[f"color{i + 8}"], bg, 9)
    need("accent on background", acc["accent"], bg, 3)
    need("text on accent", acc["on_accent"], acc["accent"], 4.5)
    need("selection", d["selection_foreground"], d["selection_background"], 4.5)
    need("active tab", d["active_tab_foreground"], d["active_tab_background"], 4.5)
    need("inactive tab", d["inactive_tab_foreground"], d["inactive_tab_background"], 4.5)

    r = open(f"{out}/rofi.rasi").read()
    rd = dict(re.findall(r"^\s*([\w-]+):\s*(#[0-9a-f]{6,8});", r, re.M))
    solid = rd["bg-solid"][:7]
    need("rofi text", rd["fg"], solid, 13)
    need("rofi dim text", rd["fg-dim"], solid, 7.5)
    need("rofi inactive button", rd["fg-dim"], blend(rd["bg-alt"][:7], int(rd["bg-alt"][7:9], 16) / 255, solid), 7)
    need("rofi selected row", rd["on-accent"], rd["accent"], 4.5)
    dn = open(f"{out}/dunst.conf").read()
    for section, fg_min in (("urgency_low", 4.5), ("urgency_normal", 7), ("urgency_critical", 7)):
        m = re.search(rf"\[{section}\]\s+background = \"(#[0-9a-f]{{6}})[0-9a-f]{{2}}\"\s+foreground = \"(#[0-9a-f]{{6}})\"", dn)
        if not m:
            problems.append(f"dunst {section} malformed")
        else:
            need(f"dunst {section} text", m.group(2), m.group(1), fg_min)
    tm = open(f"{out}/tools/tmux/theme.conf").read()
    m = re.search(r'window-status-current-format "#\[fg=(#\w{6}),bg=(#\w{6})', tm)
    bt = open(f"{out}/tools/btop/themes/matugen.theme").read()
    yz = open(f"{out}/tools/yazi/flavors/matugen.yazi/flavor.toml").read()
    ym = re.search(r'\[indicator\]\s+current = \{ fg = "(#\w{6})", bg = "(#\w{6})"', yz)
    bm = (re.search(r'selected_fg\]="(#\w{6})"', bt), re.search(r'selected_bg\]="(#\w{6})"', bt),
          re.search(r'inactive_fg\]="(#\w{6})"', bt))
    if not (m and ym and all(bm)):
        problems.append("tmux/btop/yazi theme malformed")
    else:
        need("tmux active window", m.group(1), m.group(2), 4.5)
        need("yazi hovered row", ym.group(1), ym.group(2), 4.5)
        need("btop selected", bm[0].group(1), bm[1].group(1), 4.5)
        need("btop inactive text", bm[2].group(1), rd["bg-solid"], 4.5)
    wb = open(f"{out}/tools/waybar/colors.css").read()
    wv = dict(re.findall(r"@define-color (\w+) (#[0-9a-f]{6});", wb))
    if not all(k in wv for k in ("bg_solid", "block_solid", "outline", "fg", "fg_dim", "accent", "on_accent", "urgent", "on_urgent")):
        problems.append("waybar colors malformed")
    else:
        need("waybar active workspace", wv["on_accent"], wv["accent"], 4.5)
        need("waybar text", wv["fg"], wv["bg_solid"], 13)
        need("waybar dim text", wv["fg_dim"], wv["bg_solid"], 7.5)
        need("waybar block text", wv["fg"], wv["block_solid"], 11)
        need("waybar block dim text", wv["fg_dim"], wv["block_solid"], 6.5)
        need("waybar block outline visible", wv["outline"], wv["bg_solid"], 1.3)
        need("waybar urgent", wv["on_urgent"], wv["urgent"], 4.5)
    for v in ("3.0", "4.0"):
        g = open(f"{out}/tools/gtk-{v}/gtk.css").read()
        if len(re.findall(r"^@define-color \w+ (#[0-9a-f]{6}|rgba\([^)]*\));$", g, re.M)) < 40:
            problems.append(f"gtk-{v} colors malformed")
    for n in (5, 6):
        q = open(f"{out}/tools/qt{n}ct/colors/matugen.conf").read()
        for key in ("active_colors", "inactive_colors", "disabled_colors"):
            m = re.search(rf"^{key}=(.*)$", q, re.M)
            if not m or len(re.findall(r"#ff[0-9a-f]{6}", m.group(1))) != 21:
                problems.append(f"qt{n}ct {key} malformed")
    if len(re.findall(r"^\$lock_\w+\s+= rgba?\([0-9a-f]{6,8}\)", open(f"{out}/hyprlock.conf").read(), re.M)) != 5:
        problems.append("hyprlock colors malformed")
    if not re.search(r"rgba\([0-9a-f]{8}\)", open(f"{out}/hypr.lua").read()):
        problems.append("hyprland colors malformed")
    if expected_hue is not None and scheme != MONOCHROME:
        e, ea = hue_diff(hue_of(source), expected_hue), hue_diff(hue_of(acc["accent"]), expected_hue)
        if e > 25:
            problems.append(f"source hue off by {e:.0f} deg ({source})")
        if ea > 35:
            problems.append(f"accent hue off by {ea:.0f} deg ({acc['accent']})")
    return problems


def cli_check(images):
    """Every image through the same steps as a real change, into a temporary folder: readable text everywhere,
    accent usable for borders and selected rows, source hue matching the picture for the synthetic images, no crashes.
    Exit status 1 if anything fails. Nothing live is touched."""
    for tool in ("ffmpeg", "matugen"):
        if not shutil.which(tool):
            sys.exit(f"theme check: {tool} not found")
    with tempfile.TemporaryDirectory(prefix="theme-check-") as tmp:
        out = f"{tmp}/out"
        os.makedirs(out)
        cfg = sandbox_config(out)
        expected = {}
        if not images:
            syn = f"{tmp}/synthetic"
            os.makedirs(syn)
            expected = make_synthetic(syn)
            images = sorted(glob.glob(f"{syn}/*")) + all_wallpapers()
        rows, failures = [], 0
        print(f"{'image':36} {'source':9} {'accent':8} {'text':8} {'sec':>5}  result")
        for img in images:
            name, t0 = os.path.basename(img), time.time()
            res = run_pipeline(img, out, cfg)
            if isinstance(res, str):
                problems, source, acc = [res], "-", {"accent": "-", "on_accent": "-"}
            else:
                source, scheme, acc = res
                problems = check_one(out, source, scheme, acc, expected.get(name))
                source = "(grey)" if scheme == MONOCHROME else source
            dt = time.time() - t0
            rows.append(dt)
            failures += bool(problems)
            print(f"{name[:36]:36} {source:9} {acc['accent']:8} {acc['on_accent']:8} {dt:5.2f}  {'FAIL' if problems else 'ok'}")
            for p in problems:
                print(f"      - {p}")
        print(f"\n{len(rows)} images, {failures} with problems, mean {sum(rows) / len(rows):.2f}s, slowest {max(rows):.2f}s")
        sys.exit(1 if failures else 0)


def main():
    argv = sys.argv[1:]
    cmd = argv[0] if argv else ""
    try:
        if cmd == "menu":
            return menu_themes() if argv[1:2] == ["themes"] else menu_wallpapers()
        if cmd == "swatches" and len(argv) == 2:
            return cli_swatches(argv[1])
        if cmd == "icons":
            return make_icons(force="--force" in argv)
        if cmd == "check":
            return cli_check(argv[1:])
        if cmd in ("-h", "--help", "help"):
            print(__doc__)
            return
        cli_apply(argv)
    except ThemeError as e:
        die(str(e))


if __name__ == "__main__":
    main()
