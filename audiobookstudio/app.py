"""Starts the program."""
import sys

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, GLib  # noqa: E402

from .host import ID  # noqa: E402
from .ui.widgets import NAME  # noqa: E402
from .ui.window import Window  # noqa: E402


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id=ID, flags=Gio.ApplicationFlags.HANDLES_OPEN)

    def do_activate(self):
        (self.props.active_window or Window(self)).present()

    def do_open(self, files, n, hint):
        self.do_activate()
        self.props.active_window.load([f.get_path() for f in files if f.get_path()])


def main():
    GLib.set_application_name(NAME)
    return App().run(sys.argv)
