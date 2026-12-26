"""How many chapters: one per file, a number, or a lookup."""
from gi.repository import Adw, Gtk

from ..core import audio, model
from .widgets import button, esc


class ChapterSetup:
    def scope(self, book=None):
        """The book meant when several are in the project: the given one, the selected one, or the first."""
        books = self.p["books"]
        if not books:
            return None
        f = model.by_id(self.p["files"], self.sel)
        return next((b["id"] for b in books if b["id"] in (book, self.sel, f and f["book"])), books[0]["id"]) \
            if not model.by_id(books, book) else book

    def ask_chapters(self, book=None):
        """How many chapters: one per file, a number, or look the book up."""
        book = self.scope(book)
        files, now = model.files_of(self.p, book), len(model.chapters_of(self.p, book))
        total = sum(f["duration"] for f in files)
        name = model.by_id(self.p["books"], book)["name"] if book else ""
        d = Adw.Dialog(title="How many chapters?", content_width=520)
        page = Adw.PreferencesPage()
        g = Adw.PreferencesGroup(title=esc(name), description=f"{len(files)} file{'s' * (len(files) > 1)}, {model.clock(total)}")

        def close(fn):
            return lambda *_: (d.close(), fn())

        def row(title, sub, icon, fn):
            r = Adw.ActionRow(title=title, subtitle=esc(sub), subtitle_lines=0, activatable=True)
            r.add_prefix(Gtk.Image(icon_name=icon))
            r.add_suffix(Gtk.Image(icon_name="go-next-symbolic"))
            r.connect("activated", close(fn))
            g.add(r)
        row("Look up the book", "Finds the real chapter names, cover, author and reader online", "system-search-symbolic",
            lambda: self.look_up(book))
        if now != len(files):
            row(f"Keep the {now} chapters it has now", "For example the ones stored in the files", "object-select-symbolic", lambda: None)
        row("One chapter per file", f"{len(files)} chapter{'s' * (len(files) > 1)}, named after the files", "view-list-symbolic",
            lambda: self.edit(lambda: model.per_file(self.p, book)))
        spin = Adw.SpinRow.new_with_range(1, 999, 1)
        spin.set_title("This many chapters")
        spin.set_subtitle("Finds the most likely places by listening for pauses" if len(files) < 2 else
                          "Finds the most likely places at the start of files and in pauses")
        spin.set_subtitle_lines(0)
        spin.add_prefix(Gtk.Image(icon_name="view-continuous-symbolic"))
        spin.set_value(max(now, 1))
        spin.add_suffix(button(None, None, lambda: (spin.update(), close(lambda: self.set_amount(int(spin.get_value()), book))()), "Set"))
        g.add(spin)
        page.add(g)
        view = Adw.ToolbarView(content=page)
        view.add_top_bar(Adw.HeaderBar())
        d.set_child(view)
        d.present(self)
        return d

    def set_amount(self, n, book=None):
        files = model.files_of(self.p, book)
        if n == len(files):
            return self.edit(lambda: model.per_file(self.p, book))

        def done(at):
            marks = [{"start": t, "name": f"Chapter {i}"} for i, t in enumerate(at, 1)]
            k = self.edit(lambda: model.place(self.p, marks, book, 0))
            self.toast(f"{k} chapters set. Play the starts to check them." if k == n else
                       f"Only {k} likely places found for {n} chapters", "Undo", self.do_undo)
        self.busy("Finding chapters", lambda pr: audio.places(files, n, pr), done)
