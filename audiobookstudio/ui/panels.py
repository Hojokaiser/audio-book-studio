"""The side panel: one file, one chapter or one book."""
import os

from gi.repository import Adw, GLib, Gtk

from ..core import audio, model
from .widgets import button, esc


class Panels:
    def rebuild_side(self):
        # not inside the signal of a row that is about to be replaced
        GLib.idle_add(lambda: self.side.set_child(self.inspector()) and False)

    def entry(self, g, title, obj, key, hook=None):
        r = Adw.EntryRow(title=title, text=obj.get(key) or "")
        state = {"pushed": False}

        def upd(*_):
            if not state["pushed"]:
                self.push()
                state["pushed"] = True
            obj[key] = r.get_text()
            if hook:
                hook()
            self.changed(False)
        r.connect("changed", upd)
        g.add(r)
        return r

    def combo(self, g, title, names, current, fn, subtitle=None):
        r = Adw.ComboRow(title=title, model=Gtk.StringList.new(names), selected=current)
        if subtitle:
            r.set_subtitle(subtitle)
        r.connect("notify::selected", lambda *_: fn(r.get_selected()))
        g.add(r)

    def inspector(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18, margin_top=14, margin_bottom=18,
                      margin_start=14, margin_end=14)

        def group(title, desc=None):
            g = Adw.PreferencesGroup(title=title, description=desc)
            box.append(g)
            return g
        f, c = model.by_id(self.p["files"], self.sel), model.by_id(self.p["chapters"], self.sel)
        b = model.by_id(self.p["books"], self.sel)
        if f:
            self.file_panel(f, group, box)
        elif c:
            self.chapter_panel(c, group, box)
        elif b:
            self.one_book_panel(b, group, box)
        else:
            self.book_panel(group)
        return box

    def remove_button(self, box, text):
        b = button(None, None, self.delete, text, ["destructive-action"])
        b.set_halign(Gtk.Align.CENTER)
        box.append(b)

    def file_panel(self, f, group, box):
        g = group("File", esc(f["path"]))
        r = Adw.ActionRow(title=model.clock(f["duration"]), subtitle=esc(audio.describe(f)))
        r.add_suffix(button("media-playback-start-symbolic", "Play", lambda: self.player.play(f), css=["flat"]))
        g.add(r)
        why = audio.plan(self.p)["why"].get(f["id"])
        g.add(Adw.ActionRow(title="Converted" if why else "Copied without re-encoding", subtitle=esc(why or ""), subtitle_lines=0))
        g = group("Leads to")
        chs = self.p["chapters"]
        names = Gtk.StringList.new(["No chapter mark", "New chapter"] + [c["name"] or "No name" for c in chs])
        for a in f["parts"]:
            cur = next((i for i, c in enumerate(chs, 2) if c["id"] == a["chapter"]), 0)

            def go(i, a=a, cur=cur):
                if i != cur:
                    self.on_linked(None, f["id"], a["id"], None if i == 0 else "new" if i == 1 else chs[i - 2]["id"])
            r = Adw.ComboRow(title=model.clock(a["start"], a["start"] % 1000 > 0), model=names, selected=cur)
            r.connect("notify::selected", lambda r, _, go=go: go(r.get_selected()))
            r.add_prefix(button("media-playback-start-symbolic", "Play from here", lambda a=a: self.player.play(f, a["start"]), css=["flat"]))
            if a["start"]:
                r.add_suffix(button("user-trash-symbolic", "Remove this mark", lambda a=a: self.edit(
                    lambda: model.remove_part(self.p, f["id"], a["id"])), css=["flat"]))
            g.add(r)
        fs = [x for x in self.p["files"] if x.get("book") == f.get("book")]
        g = group("Book")
        books = self.p["books"]
        if books:
            def into(i):
                b = books[i]["id"]
                if b != f["book"]:
                    last = max(k for k, x in enumerate(self.p["files"]) if x["book"] == b)
                    self.on_moved(None, f["id"], last + 1, b)
            self.combo(g, "Belongs to", [b["name"] or "No name" for b in books],
                       next(i for i, b in enumerate(books) if b["id"] == f["book"]), into)
        r = Adw.ActionRow(title="Start a new book here", subtitle="This file and the ones after it")
        r.add_suffix(button(None, None, lambda: self.select(self.edit(lambda: model.start_book(self.p, f["id"]))), "Start"))
        r.set_sensitive(fs[0] is not f)
        g.add(r)
        g = group("More chapters in this file", "Play the file and choose “Start chapter here”, type a time, or look for pauses.")
        r = Adw.EntryRow(title="Start a chapter at, like 1:02:30", show_apply_button=True)

        def at(r):
            try:
                self.split_at(f["id"], model.parse_clock(r.get_text()))
            except ValueError:
                self.toast("Write the time like 1:02:30")
        r.connect("apply", at)
        g.add(r)
        r = Adw.ActionRow(title="Find pauses", subtitle="Suggests chapters where the voice rests")
        r.add_suffix(button(None, None, lambda: self.find_pauses(f), "Find…"))
        g.add(r)
        self.remove_button(box, "Remove file")

    def one_book_panel(self, b, group, box):
        books, files = self.p["books"], [f for f in self.p["files"] if f["book"] == b["id"]]
        i = books.index(b)
        g = group(f"Book {i + 1} of {len(books)}")
        self.entry(g, "Name", b, "name")
        r = Adw.ActionRow(title="Playing order", subtitle="Or drag the book in the flow")
        for icon, tip, to, on in (("go-up-symbolic", "Earlier", i - 1, i > 0), ("go-down-symbolic", "Later", i + 2, i < len(books) - 1)):
            x = button(icon, tip, lambda to=to: self.on_moved(None, b["id"], to), css=["flat"])
            x.set_sensitive(on)
            r.add_suffix(x)
        g.add(r)
        g.add(Adw.ActionRow(title=model.clock(sum(f["duration"] for f in files)), subtitle=f"{len(files)} file{'s' * (len(files) > 1)}"))
        x = button(None, None, lambda: self.edit(lambda: model.join_book(self.p, b["id"])),
                   "Join with the book before" if i else "Join with the next book" if len(books) > 1 else "No separate book")
        x.set_halign(Gtk.Align.CENTER)
        box.append(x)
        x = button("system-search-symbolic", "Look the book up, or choose how many chapters it has",
                   lambda: self.ask_chapters(b["id"]), "Set up chapters")
        x.set_halign(Gtk.Align.CENTER)
        box.append(x)
        self.remove_button(box, "Remove book")

    def chapter_panel(self, c, group, box):
        g = group("Chapter")
        self.entry(g, "Name", c, "name", lambda: c.update(auto=False))
        parts = model.used(self.p).get(c["id"], [])
        g = group("Sound", None if parts else "Nothing leads here, so this chapter is left out. Drag a dot to it.")
        for f, a in parts:
            r = Adw.ActionRow(title=esc(os.path.basename(f["path"])), title_lines=1, subtitle="from " + model.clock(a["start"]))
            r.add_suffix(button("media-playback-start-symbolic", "Play", lambda f=f, a=a: self.player.play(f, a["start"]), css=["flat"]))
            g.add(r)
        self.remove_button(box, "Remove chapter")
