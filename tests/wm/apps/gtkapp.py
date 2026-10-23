#!/usr/bin/env python3
# A GTK4 test app for the window-management tests (draws its own title bar,
# like Brave / Nautilus / GNOME apps).
#   gtkapp.py APP_ID [--dialog] [--unmaximize-after MS] [--maximize-after MS]
#             [--minimize-after MS] [--size WxH] [--csd]
# --csd: a header bar like GNOME apps (the app draws its own title bar);
# without it GTK asks for a server-side frame (it gets our hyprbars bar).
# --dialog opens a small child window (transient for the main one) after 400 ms.
# The *-after options call the toplevel request a CSD button would send.
import sys

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gio, GLib, Gtk  # noqa: E402

app_id = sys.argv[1]
args = sys.argv[2:]


def opt(name, default=None):
    return args[args.index(name) + 1] if name in args else default


def activate(app):
    win = Gtk.ApplicationWindow(application=app, title=app_id)
    w, h = (int(v) for v in opt("--size", "700x450").split("x"))
    win.set_default_size(w, h)
    win.set_child(Gtk.Label(label=app_id))
    if "--csd" in args:
        win.set_titlebar(Gtk.HeaderBar())
    win.present()

    if "--dialog" in args:
        def dialog():
            d = Gtk.Window(title=app_id + "-dialog", transient_for=win)
            d.set_default_size(400, 260)
            d.set_child(Gtk.Label(label="dialog"))
            d.present()
            return False

        GLib.timeout_add(400, dialog)

    for name, call in (("--unmaximize-after", win.unmaximize), ("--maximize-after", win.maximize), ("--minimize-after", win.minimize)):
        if name in args:
            GLib.timeout_add(int(opt(name)), lambda c=call: (c(), False)[1])


app = Gtk.Application(application_id=app_id, flags=Gio.ApplicationFlags.NON_UNIQUE)
app.connect("activate", activate)
app.run([sys.argv[0]])
