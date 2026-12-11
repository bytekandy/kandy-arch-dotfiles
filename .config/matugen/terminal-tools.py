#!/usr/bin/env python3
"""Theme tmux, btop and yazi from the terminal's final color theme.

Reads ~/.config/kitty/current-theme.conf (the generated theme after the contrast guard, or a
pinned per-wallpaper theme) and writes:
  ~/.config/tmux/theme.conf                                  sourced at the end of tmux.conf
  ~/.config/btop/themes/matugen.theme                        btop color_theme = "matugen"
  ~/.config/yazi/flavors/matugen.yazi/flavor.toml            yazi [flavor] dark/light = "matugen"
  ~/.config/nvim/lua/matugen_palette.lua                     read by nvim's colors/matugen.lua, which reloads live
Because everything derives from the terminal theme, these tools always match kitty and inherit its
contrast guarantees. yazi already uses the terminal's ANSI colors for most things, so its flavor only
sets the accent driven parts.
Standard library only.
"""
import os
import re
import sys

HOME = os.path.expanduser("~")
# TERMINAL_TOOLS_THEME / TERMINAL_TOOLS_OUT let the stress test run this in a sandbox.
THEME = os.environ.get("TERMINAL_TOOLS_THEME", f"{HOME}/.config/kitty/current-theme.conf")
OUT = os.environ.get("TERMINAL_TOOLS_OUT", f"{HOME}/.config")


def load():
    d = {}
    for line in open(THEME):
        m = re.match(r"^(\w+)\s+(#[0-9a-fA-F]{6})\s*$", line)
        if m:
            d[m.group(1)] = m.group(2).lower()
    return d


def blend(a, b, t=0.5):
    x = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    y = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#%02x%02x%02x" % tuple(round(p + (q - p) * t) for p, q in zip(x, y))


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def tmux(c):
    return f'''# Generated from kitty's current-theme.conf by matugen/terminal-tools.py. Do not edit.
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
        return (f'theme[{name}_start]="{lo}"\ntheme[{name}_mid]="{mid or blend(lo, hi)}"\n'
                f'theme[{name}_end]="{hi}"\n')
    t = f'''# Generated from kitty's current-theme.conf by matugen/terminal-tools.py. Do not edit.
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
    return f'''# Generated from kitty's current-theme.conf by matugen/terminal-tools.py. Do not edit.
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
    sel = blend(c["bg"], c["acc"], 0.22)
    raised = blend(c["bg"], c["fg"], 0.09)
    curline = blend(c["bg"], c["fg"], 0.05)
    rows = [("bg", c["bg"]), ("fg", c["fg"]), ("dim", c["dim"]), ("mute", c["mute"]), ("acc", c["acc"]),
            ("on", c["on"]), ("line", c["line"]), ("sel", sel), ("raised", raised), ("curline", curline),
            ("red", c["c9"]), ("green", c["c10"]), ("yellow", c["c11"]), ("blue", c["c12"]),
            ("magenta", c["c13"]), ("cyan", c["c14"])]
    body = "".join(f'    {k} = "{v}",\n' for k, v in rows)
    return f"-- Generated from kitty's current-theme.conf by matugen/terminal-tools.py. Do not edit.\nreturn {{\n{body}}}\n"


def main():
    d = load()
    need = ["background", "foreground", "active_tab_background", "active_tab_foreground"]
    if any(k not in d for k in need):
        sys.exit(f"terminal-tools: {THEME} lacks one of {need}")
    c = {
        "bg": d["background"], "fg": d["foreground"],
        "acc": d["active_tab_background"], "on": d["active_tab_foreground"],
        "dim": d.get("color7", d["foreground"]),
        "mute": d.get("color8", d.get("color7", d["foreground"])),
        # a subtle line/track color: the theme's own inactive border, else a hair above the background
        "line": d.get("inactive_border_color") or d.get("color0") or blend(d["background"], d["foreground"], 0.2),
    }
    for i in range(1, 16):
        c[f"c{i}"] = d.get(f"color{i}", d["foreground"])
    write(f"{OUT}/tmux/theme.conf", tmux(c))
    write(f"{OUT}/btop/themes/matugen.theme", btop(c))
    write(f"{OUT}/yazi/flavors/matugen.yazi/flavor.toml", yazi(c))
    write(f"{OUT}/nvim/lua/matugen_palette.lua", nvim(c))


if __name__ == "__main__":
    main()
