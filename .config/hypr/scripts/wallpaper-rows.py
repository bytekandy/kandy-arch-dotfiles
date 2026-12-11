#!/usr/bin/env python3
"""Rows for the rofi wallpaper and theme pickers.

  wallpaper-rows.py wallpapers THEME --index FILE    one row per wallpaper of THEME ("all" = every one)
  wallpaper-rows.py themes --index FILE              one row per theme (a theme is a folder of wallpapers)

Prints rofi dmenu rows ("label NUL icon US thumbnail") on stdout and writes what each row stands for
(a wallpaper path or a theme name) to FILE, one per line, so the caller can map rofi's row number back.

Wallpaper thumbnails keep the picture's real aspect ratio and carry a strip of the five colors the
wallpaper would produce (background, accent, text, two more), computed by matugen/swatches.py.
Theme thumbnails are a collage of the first wallpapers of the folder.
Rows are ordered: favorites, then recent ones, then the rest (by name, or by accent hue with SORT=hue).
Thumbnails and swatches are cached in $WALLPAPER_THUMBS and rebuilt when the image changes.
Standard library only; images are decoded by ffmpeg.
"""
import colorsys
import concurrent.futures as cf
import hashlib
import os
import subprocess
import sys

HOME = os.path.expanduser("~")
WALL_DIR = os.environ.get("WALLPAPER_DIR", f"{HOME}/Pictures/Wallpapers")
THUMBS = os.environ.get("WALLPAPER_THUMBS", f"{HOME}/.cache/wallpaper-thumbs")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME", f"{HOME}/.local/state"), "wallpapers")
CACHE_CURRENT = f"{HOME}/.cache/current_wallpaper"
CACHE_THEME = f"{HOME}/.cache/current_theme"
SWATCHES = f"{HOME}/.config/matugen/swatches.py"
OVERRIDES = f"{HOME}/.config/matugen/overrides"
EXT = (".jpg", ".jpeg", ".png", ".webp")
SIZE = 254          # thumbnail edge; rofi shows icons in a square box
BAR = 14            # height of the swatch strip
LOOSE = "general"   # theme name of images lying directly in the wallpaper folder
VERSION = "v5"
RECENT_SHOWN = 5


def read_lines(path):
    try:
        return [l.rstrip("\n") for l in open(path) if l.strip()]
    except OSError:
        return []


def all_wallpapers():
    found = []
    for root, dirs, files in os.walk(WALL_DIR, followlinks=True):
        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
        found += [os.path.join(root, f) for f in sorted(files) if not f.startswith(".") and f.lower().endswith(EXT)]
    return sorted(found)


def theme_of(path):
    rel = os.path.relpath(path, WALL_DIR)
    return rel.split(os.sep)[0] if os.sep in rel else LOOSE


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


def wall_thumb(img):
    name = os.path.splitext(os.path.basename(img))[0]
    key = key_for(img, mtime(img), mtime(f"{OVERRIDES}/{name}.conf"), mtime(SWATCHES))
    png, pal = f"{THUMBS}/{key}.png", f"{THUMBS}/{key}.pal"
    if not (os.path.getsize(pal) if os.path.exists(pal) else 0) or not os.path.exists(png):
        r = subprocess.run(["python3", "-I", SWATCHES, img], capture_output=True, text=True)
        pal_text = r.stdout.strip() or "#222222 #888888 #dddddd #888888 #888888 color"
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
        with open(pal, "w") as f:
            f.write(pal_text + "\n")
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


def emit(rows, index_file):
    with open(index_file, "w") as idx:
        out = sys.stdout
        for label, thumb, ref in rows:
            idx.write(ref + "\n")
            out.write(f"{label}\0icon\x1f{thumb}\n")


def wallpapers(theme, index_file):
    everything = all_wallpapers()
    files = everything if theme == "all" else [f for f in everything if theme_of(f) == theme]
    os.makedirs(THUMBS, exist_ok=True)
    with cf.ThreadPoolExecutor(4) as ex:
        made = dict(zip(files, ex.map(wall_thumb, files)))
        list(ex.map(wall_thumb, [f for f in everything if f not in made]))   # keep other themes warm too
    cur = (read_lines(CACHE_CURRENT) or [""])[0]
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
        elif os.environ.get("SORT") == "hue":
            sub = hue_key(made[f][1])
        else:
            sub = f.lower()
        return (group, sub)

    rows = []
    for f in sorted(files, key=order):
        rel = os.path.relpath(f, WALL_DIR)
        label = os.path.basename(os.path.splitext(rel)[0])   # the folder is the theme, shown in the header
        pal = (read_lines(made[f][1]) or [""])[0].split()
        mono = len(pal) >= 6 and pal[5] == "mono"
        mark = ("● " if f == cur else "") + ("★ " if f in favs else "")
        rows.append((f"{mark}{label}" + ("  (mono)" if mono else ""), made[f][0], f))
    # drop thumbnails of images that are gone or changed
    keep = set()
    for f in everything:
        for p in wall_thumb(f):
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
    emit(rows, index_file)


def themes_list(everything):
    grouped = {}
    for f in everything:
        grouped.setdefault(theme_of(f), []).append(f)
    return dict(sorted(grouped.items()))


def themes(index_file):
    everything = all_wallpapers()
    grouped = themes_list(everything)
    os.makedirs(THUMBS, exist_ok=True)
    cur_theme = (read_lines(CACHE_THEME) or ["all"])[0]
    if cur_theme != "all" and cur_theme not in grouped:
        cur_theme = "all"
    entries = [("all", everything)] + list(grouped.items())
    # a collage of a few pictures from different folders for "all"
    firsts = [v[0] for v in grouped.values()]
    rows = []
    for name, files in entries:
        thumb = collage_thumb(firsts if name == "all" else files)
        mark = "● " if name == cur_theme else ""
        rows.append((f"{mark}{name}  ·  {len(files)}", thumb, name))
    emit(rows, index_file)


def main():
    argv = sys.argv[1:]
    if "--index" not in argv:
        sys.exit("usage: wallpaper-rows.py wallpapers THEME|themes --index FILE")
    i = argv.index("--index")
    index_file = argv[i + 1]
    argv = argv[:i] + argv[i + 2:]
    if argv[:1] == ["wallpapers"] and len(argv) == 2:
        wallpapers(argv[1], index_file)
    elif argv[:1] == ["themes"]:
        themes(index_file)
    else:
        sys.exit("usage: wallpaper-rows.py wallpapers THEME|themes --index FILE")


if __name__ == "__main__":
    main()
