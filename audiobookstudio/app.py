"""Starts the program."""
import sys

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, GLib  # noqa: E402

from .core import credit  # noqa: E402
from .host import ID  # noqa: E402
from .ui.widgets import NAME  # noqa: E402
from .ui.window import Window  # noqa: E402


def changed_copy(app):
    """The only thing a changed copy shows. The address is written here, because the changed file cannot be trusted."""
    win = Adw.ApplicationWindow(application=app, title=NAME, default_width=640, default_height=420)
    view = Adw.ToolbarView(content=Adw.StatusPage(
        title="This copy was changed",
        description="The file that says who made this app is missing, damaged or was changed, so the app does not start. "
                    "Your books and projects are safe.\n\nThe real app is free, for everyone:\nhojokaiser.github.io/audio-book-studio"))
    view.add_top_bar(Adw.HeaderBar())
    win.set_content(view)
    return win


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id=ID, flags=Gio.ApplicationFlags.HANDLES_OPEN)

    def do_activate(self):
        (self.props.active_window or (Window(self) if credit.read() else changed_copy(self))).present()

    def do_open(self, files, n, hint):
        self.do_activate()
        if not credit.read():
            return
        self.props.active_window.load([f.get_path() for f in files if f.get_path()])


def main():
    GLib.set_application_name(NAME)
    return App().run(sys.argv)
