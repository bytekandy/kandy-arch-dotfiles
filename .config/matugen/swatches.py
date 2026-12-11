#!/usr/bin/env python3
"""Print the palette a wallpaper would produce, without applying anything.

Usage: swatches.py IMAGE
Output, one line: "<bg> <accent> <fg> <secondary> <tertiary> <color|mono>"

Runs the same steps as hypr/scripts/theme.sh (dominant color, matugen, accent.py, and the optional
per-wallpaper override file), so the swatches in the wallpaper picker match the real result.
Exit status 1 and no output when the palette cannot be computed. Standard library only.
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OVERRIDES = os.path.expanduser("~/.config/matugen/overrides")


def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def overrides(name):
    path = f"{OVERRIDES}/{name}.conf"
    found = {}
    if os.path.exists(path):
        for m in re.finditer(r'^\s*(SOURCE|SCHEME|CONTRAST)="?([^"\n]*)"?\s*$', open(path).read(), re.M):
            found[m.group(1)] = m.group(2)
    return found


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: swatches.py IMAGE")
    img = sys.argv[1]
    name = os.path.splitext(os.path.basename(img))[0]
    o = overrides(name)
    source, scheme, mono = o.get("SOURCE", ""), o.get("SCHEME", ""), False
    if not source:
        r = run(["python3", "-I", f"{HERE}/dominant-color.py", img])
        source = r.stdout.strip()
        if not source:
            source, scheme, mono = "#808080", scheme or "scheme-monochrome", True
    scheme = scheme or "scheme-fidelity"
    mono = mono or scheme == "scheme-monochrome"
    palette = run(["matugen", "--dry-run", "-t", scheme, "-m", "dark", "--contrast", o.get("CONTRAST", "0"),
                   "-j", "hex", "color", "hex", source]).stdout
    acc = run(["python3", "-I", f"{HERE}/accent.py"], input=palette).stdout
    try:
        c = json.loads(palette)["colors"]
        accent = json.loads(acc)["accent"]
        pick = lambda k: c[k]["default"]["color"]
        print(pick("surface"), accent, pick("on_surface"), pick("secondary"), pick("tertiary"),
              "mono" if mono else "color")
    except (ValueError, KeyError):
        sys.exit(1)


if __name__ == "__main__":
    main()
