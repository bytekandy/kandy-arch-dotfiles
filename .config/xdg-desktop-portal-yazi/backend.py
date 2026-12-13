#!/usr/bin/env python3
"""File chooser backend for xdg-desktop-portal that opens yazi in a floating kitty window.

Upload and save dialogs of Zen, electron and GTK apps end up here (xdg-desktop-portal/portals.conf and
~/.local/share/xdg-desktop-portal/portals/yazi.portal point the FileChooser interface at this service).
Started from hypr/lua/start.lua. Needs python-gobject, kitty and yazi, nothing else.

  open file(s)    pick with Enter on a file (select several with Space first, if the app allows it)
  open folder     go to the folder and press q; Q cancels
  save file       the suggested name is created in yazi's start folder and shown first: press Enter on it,
                  or create a new file with a and press Enter on that. Picking an existing file asks first.
  save to folder  (several files) go to the folder and press q; Q cancels

Tests: YAZI_PORTAL_TERM replaces the terminal command, it gets "yazi ARGS..." as its arguments.
Filters, choices and the parent window of the request are ignored.
"""
import os
import shlex
import subprocess
import sys
import tempfile

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

BUS_NAME = "org.freedesktop.impl.portal.desktop.yazi"
VERSION = 3

XML = """
<node>
  <interface name="org.freedesktop.impl.portal.FileChooser">
    <method name="OpenFile">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFile">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFiles">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <property name="version" type="u" access="read"/>
  </interface>
</node>
"""
REQUEST_XML = """
<node>
  <interface name="org.freedesktop.impl.portal.Request">
    <method name="Close"/>
  </interface>
</node>
"""

OK, CANCELLED, FAILED = 0, 1, 2
STATE = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "yazi-portal")
LAST = os.path.join(STATE, "last-dir")

conn = None
requests = {}  # handle -> Gio.Subprocess currently shown for it


def log(msg):
    print(f"yazi-portal: {msg}", file=sys.stderr, flush=True)


def notify(msg):
    try:
        subprocess.Popen(["notify-send", "-u", "low", "File picker", msg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


def bytes_path(v):
    """a{sv} paths arrive as NUL terminated byte arrays"""
    if isinstance(v, (list, tuple)):  # "ay" nested inside "aay" unpacks to a list of ints
        v = bytes(v)
    if isinstance(v, (bytes, bytearray)):
        return bytes(v).rstrip(b"\0").decode(errors="surrogateescape")
    return str(v)


def start_dir(opts):
    for key in ("current_file", "current_folder"):
        if key in opts:
            p = bytes_path(opts[key])
            p = p if os.path.isdir(p) else os.path.dirname(p)
            if os.path.isdir(p):
                return p
    try:
        with open(LAST) as f:
            p = f.read().strip()
        if os.path.isdir(p):
            return p
    except OSError:
        pass
    return os.path.expanduser("~")


def remember(path):
    d = path if os.path.isdir(path) else os.path.dirname(path)
    try:
        os.makedirs(STATE, exist_ok=True)
        with open(LAST, "w") as f:
            f.write(d)
    except OSError:
        pass


def terminal_prefix(title):
    custom = os.environ.get("YAZI_PORTAL_TERM")
    if custom:
        return shlex.split(custom)
    return ["kitty", "--class", "float-yazi", "--title", title]


def read_lines(path):
    try:
        with open(path) as f:
            return [l.rstrip("\n") for l in f if l.strip()]
    except OSError:
        return []


def confirm_overwrite(path):
    """ask before an existing file is picked as the save target"""
    theme = os.path.expanduser("~/.config/rofi/theme.rasi")
    try:
        r = subprocess.run(
            ["rofi", "-dmenu", "-i", "-no-custom", "-format", "i", "-p", "", "-theme", theme,
             "-mesg", f"{os.path.basename(path)} exists. Replace it?",
             "-theme-str", "window { width: 520px; } mainbox { children: [ message, listview ]; } listview { lines: 2; }"],
            input="Cancel\nReplace\n", capture_output=True, text=True)
        return r.stdout.strip() == "1"
    except OSError:
        return True  # no rofi: do not block the save


class Pick:
    """one dialog: builds the yazi command, runs it, turns what yazi wrote into a portal response"""

    def __init__(self, method, title, opts):
        self.method, self.title, self.opts = method, title, opts
        self.dir = start_dir(opts)
        self.tmp = tempfile.mkdtemp(prefix="yazi-portal-", dir=os.environ.get("XDG_RUNTIME_DIR"))
        self.chooser = os.path.join(self.tmp, "chosen")
        self.cwdfile = os.path.join(self.tmp, "cwd")
        self.placeholder = None
        self.folder_mode = method == "SaveFiles" or (method == "OpenFile" and bool(opts.get("directory")))

    def command(self):
        args = ["yazi"]
        if self.folder_mode:
            args += [f"--cwd-file={self.cwdfile}", self.dir]
            hint = "q picks this folder, Q cancels"
        elif self.method == "SaveFile":
            name = opts_name(self.opts)
            self.placeholder = os.path.join(self.dir, name)
            if not os.path.exists(self.placeholder):
                try:
                    open(self.placeholder, "a").close()
                except OSError:
                    self.placeholder = None
                else:
                    self.created = True
            args += [f"--chooser-file={self.chooser}", self.placeholder or self.dir]
            hint = "Enter picks, a creates a new file"
        else:
            args += [f"--chooser-file={self.chooser}", self.dir]
            hint = "Enter picks"
        title = f"{self.title} ({hint})" if self.title else hint
        return terminal_prefix(title) + args

    created = False

    def finish(self):
        """-> (response, results)"""
        try:
            return self._finish()
        finally:
            self.cleanup()

    def _finish(self):
        if self.folder_mode:
            lines = read_lines(self.cwdfile)
            if not lines or not os.path.isdir(lines[0]):
                return CANCELLED, {}
            folder = lines[0]
            remember(folder)
            if self.method == "SaveFiles":
                names = [bytes_path(n) for n in self.opts.get("files", [])]
                paths = [os.path.join(folder, os.path.basename(n)) for n in names]
            else:
                paths = [folder]
            return OK, uris(paths)
        chosen = read_lines(self.chooser)
        if not chosen:
            return CANCELLED, {}
        if self.method == "SaveFile":
            path = chosen[0]
            if os.path.isdir(path):
                return CANCELLED, {}
            if os.path.exists(path) and not (path == self.placeholder and self.created):
                if os.path.getsize(path) > 0 and not confirm_overwrite(path):
                    return CANCELLED, {}
            remember(path)
            return OK, uris([path])
        if not self.opts.get("multiple"):
            chosen = chosen[:1]
        remember(chosen[0])
        return OK, uris(chosen)

    def cleanup(self):
        # a suggested name we created but did not end up using
        if self.placeholder and self.created:
            try:
                keep = read_lines(self.chooser)
                if self.placeholder not in keep and os.path.getsize(self.placeholder) == 0:
                    os.remove(self.placeholder)
            except OSError:
                pass
        for f in (self.chooser, self.cwdfile):
            try:
                os.remove(f)
            except OSError:
                pass
        try:
            os.rmdir(self.tmp)
        except OSError:
            pass


def opts_name(opts):
    name = opts.get("current_name")
    if isinstance(name, (bytes, bytearray)):
        name = bytes_path(name)
    return os.path.basename(name) if name else "untitled"


def uris(paths):
    return {"uris": GLib.Variant("as", [GLib.filename_to_uri(os.path.abspath(p), None) for p in paths])}


def results_variant(response, results):
    return GLib.Variant("(ua{sv})", (response, results))


def on_request_call(connection, sender, path, iface, method, params, inv):
    proc = requests.get(path)
    if proc:
        proc.force_exit()
    inv.return_value(None)


def on_method(connection, sender, path, iface, method, params, inv):
    handle, app_id, parent, title, opts = params.unpack()
    log(f"{method} from {app_id or 'unknown'}: {title!r}")
    pick = Pick(method, title, opts)
    try:
        cmd = pick.command()
        proc = Gio.Subprocess.new(cmd, Gio.SubprocessFlags.NONE)
    except (GLib.Error, OSError) as e:
        log(f"could not start the picker: {e}")
        notify("Could not start yazi")
        pick.cleanup()
        inv.return_value(results_variant(FAILED, {}))
        return

    reg = None
    try:
        reg = connection.register_object(
            handle, Gio.DBusNodeInfo.new_for_xml(REQUEST_XML).interfaces[0], on_request_call, None, None)
    except GLib.Error:
        pass
    requests[handle] = proc

    def done(p, res):
        requests.pop(handle, None)
        if reg:
            connection.unregister_object(reg)
        try:
            p.wait_finish(res)
        except GLib.Error:
            pass
        if p.get_if_exited() and p.get_exit_status() != 0 and not os.path.exists(pick.chooser) and not os.path.exists(pick.cwdfile):
            response, results = CANCELLED, {}
            pick.cleanup()
        else:
            response, results = pick.finish()
        log(f"{method} -> {response} {list(results.get('uris', []) and results['uris'].unpack())}")
        inv.return_value(results_variant(response, results))

    proc.wait_async(None, done)


def on_bus(connection, name):
    global conn
    conn = connection
    info = Gio.DBusNodeInfo.new_for_xml(XML)
    connection.register_object(
        "/org/freedesktop/portal/desktop", info.interfaces[0], on_method,
        lambda *a: GLib.Variant("u", VERSION) if a[-1] == "version" else None, None)


def on_lost(connection, name):
    log(f"lost {name}; another instance is running?")
    loop.quit()


if __name__ == "__main__":
    loop = GLib.MainLoop()
    Gio.bus_own_name(Gio.BusType.SESSION, BUS_NAME, Gio.BusNameOwnerFlags.NONE, on_bus, None, on_lost)
    log("ready")
    loop.run()
