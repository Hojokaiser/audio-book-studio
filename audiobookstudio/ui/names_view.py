"""All chapter names as text."""
from gi.repository import Adw, Gtk

from ..core import model
from .widgets import button


class NamesView:
    def names(self):
        """All chapter names as plain text, one per line."""
        chs, u = self.p["chapters"], model.used(self.p)
        d = Adw.Dialog(title="Chapter names", content_width=560, content_height=620)
        tv = Gtk.TextView(top_margin=10, bottom_margin=10, left_margin=12, right_margin=12)
        buf = tv.get_buffer()
        info = Gtk.Label(css_classes=["caption", "dim-label"], xalign=0, wrap=True)

        def lines():
            return buf.get_text(*buf.get_bounds(), False).rstrip("\n").split("\n")

        def count(*_):
            n = len(lines())
            info.set_label(f"{n} lines for {len(chs)} chapters" + (
                ". Chapters without a line keep their name." if n < len(chs) else ". Extra lines are ignored." if n > len(chs) else ""))

        def fill(fn):
            buf.set_text("\n".join(fn(i, c) for i, c in enumerate(chs, 1)))

        def from_file(c, tag):
            f, a = (u.get(c["id"]) or [(None, None)])[0]
            if not f or len(f["parts"]) > 1:
                return c["name"]
            return f["tags"].get("title") or c["name"] if tag else model.file_name(f["path"])
        buf.connect("changed", count)
        fill(lambda i, c: c["name"])
        row = Gtk.Box(spacing=6)
        for label, fn in (("File names", lambda i, c: from_file(c, False)), ("Title tags", lambda i, c: from_file(c, True)),
                          ("Chapter 1, 2, 3", lambda i, c: f"Chapter {self.flow.num.get(c['id']) or i}")):
            row.append(button(None, None, lambda fn=fn: fill(fn), label))
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin_top=6, margin_bottom=14, margin_start=14, margin_end=14)
        box.append(Gtk.Label(label="One name per line. Edit them, paste a list, or start from:", xalign=0, wrap=True))
        box.append(row)
        box.append(Gtk.ScrolledWindow(child=tv, vexpand=True, css_classes=["card"]))
        box.append(info)

        def apply():
            def go():
                for c, n in zip(chs, lines()):
                    if n.strip() and n.strip() != c["name"]:
                        c.update(name=n.strip(), auto=False)
            self.edit(go)
            d.close()
        bar = Adw.HeaderBar(show_end_title_buttons=False, show_start_title_buttons=False)
        bar.pack_start(button(None, None, d.close, "Cancel"))
        bar.pack_end(button(None, None, apply, "Apply", ["suggested-action"]))
        view = Adw.ToolbarView(content=box)
        view.add_top_bar(bar)
        d.set_child(view)
        d.present(self)
        return d, fill, apply
