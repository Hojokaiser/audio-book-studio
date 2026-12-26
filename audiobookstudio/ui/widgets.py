"""Small things several views use."""
from gi.repository import Adw, GLib, Gtk

NAME, PROJECT = "Audio Book Studio", ".audiobook"


def esc(s):
    return GLib.markup_escape_text(s)


def button(icon, tip, fn, label=None, css=()):
    b = Gtk.Button(tooltip_text=tip, css_classes=list(css), valign=Gtk.Align.CENTER)
    if icon and label:
        b.set_child(Adw.ButtonContent(icon_name=icon, label=label))
    elif label:
        b.set_label(label)
    else:
        b.set_icon_name(icon)
    b.connect("clicked", lambda *_: fn())
    return b
