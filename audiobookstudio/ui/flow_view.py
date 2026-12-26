"""What happens in the flow: dragging, linking, renaming, keys."""
from gi.repository import GLib, Gdk, Gtk

from ..core import model
from .flow import BOOK_H, CHAP_H


class FlowView:
    def select(self, i):
        self.sel = self.flow.sel = i
        self.flow.queue_draw()
        self.rebuild_side()

    def on_linked(self, _, f, part, chapter):
        if self.edit(lambda: model.link(self.p, f, part, chapter)):
            self.toast("The file moved next to the others of this chapter", "Undo", self.do_undo)

    def on_moved(self, _, i, to, book=None):
        if model.by_id(self.p["files"], i):
            self.edit(lambda: model.move_file(self.p, i, to, book))
        elif model.by_id(self.p["books"], i):
            self.edit(lambda: model.move_book(self.p, i, to))
        elif not self.edit(lambda: model.move_chapter(self.p, i, to)):
            self.undo.pop()
            self.undo_b.set_sensitive(bool(self.undo))
            self.toast("This chapter shares a file, so it cannot move. Move the file instead.")

    def on_opened(self, _, i):
        f = model.by_id(self.p["files"], i)
        self.player.play(f) if f else self.rename(i)

    def rename(self, cid):
        """A name box right on the chapter or book. Tab goes on to the next one."""
        kind = "books" if model.by_id(self.p["books"], cid) else "chapters"
        c = model.by_id(self.p[kind], cid)
        e = Gtk.Entry(text=c["name"], width_chars=34)
        pop = Gtk.Popover(child=e, position=Gtk.PositionType.BOTTOM)
        pop.set_parent(self.flow)
        r = Gdk.Rectangle()
        y, h, x = (self.flow.by[cid][0], BOOK_H, self.flow.x0) if kind == "books" else (self.flow.cy[cid], CHAP_H, self.flow.x1)
        r.x, r.y, r.width, r.height = int(x), int(y), int(self.flow.w), h
        pop.set_pointing_to(r)

        def keep(*_):
            now = model.by_id(self.p[kind], cid)
            if now and e.get_text() != now["name"]:
                self.edit(lambda: now.update(name=e.get_text(), auto=False))
            pop.popdown()

        def key(_, v, code, state):
            if v == Gdk.KEY_Tab:
                keep()
                ids = [x["id"] for x in self.p[kind]]
                if cid in ids[:-1]:
                    n = ids[ids.index(cid) + 1]
                    GLib.idle_add(lambda: (self.select(n), self.rename(n)) and False)
                return True
            return False
        k = Gtk.EventControllerKey(propagation_phase=Gtk.PropagationPhase.CAPTURE)
        k.connect("key-pressed", key)
        e.add_controller(k)
        e.connect("activate", keep)
        pop.connect("closed", lambda *_: GLib.idle_add(lambda: pop.unparent() and False))
        pop.popup()
        e.grab_focus()
        return e

    def on_key(self, c, v, code, state):
        ids = [f["id"] for f in self.p["files"]]
        if self.sel not in ids:
            ids = [x["id"] for x in self.p["books" if model.by_id(self.p["books"], self.sel) else "chapters"]] if self.sel else ids
        k = ids.index(self.sel) if self.sel in ids else -1
        if v == Gdk.KEY_Delete and self.sel:
            self.delete()
        elif v == Gdk.KEY_F2 and model.by_id(self.p["chapters"] + self.p["books"], self.sel):
            self.rename(self.sel)
        elif v in (Gdk.KEY_Up, Gdk.KEY_Down) and ids:
            up = v == Gdk.KEY_Up
            if state & Gdk.ModifierType.ALT_MASK:
                f, fs = model.by_id(self.p["files"], self.sel), self.p["files"]
                n = k - 1 if up else k + 1
                if f and 0 <= n < len(fs) and fs[n].get("book") != f.get("book"):
                    self.on_moved(None, self.sel, k, fs[n]["book"])     # over the edge into the next book
                elif self.sel and (k > 0 if up else k < len(ids) - 1):
                    self.on_moved(None, self.sel, k - 1 if up else k + 2)
            else:
                self.select(ids[max(0, k - 1) if up else min(len(ids) - 1, k + 1)])
            self.show_selected()
        else:
            return False
        return True

    def show_selected(self):
        y, h = self.flow.fy.get(self.sel) or self.flow.by.get(self.sel) or (self.flow.cy.get(self.sel, 0), CHAP_H)
        a = self.scroll.get_vadjustment()
        a.clamp_page(y - 30, y + h + 30)

    def delete(self):
        i = self.sel
        if model.by_id(self.p["files"], i):
            self.edit(lambda: model.remove_file(self.p, i))
        elif model.by_id(self.p["books"], i):
            self.edit(lambda: model.remove_book(self.p, i))
            self.toast("Book and its files taken out of this project", "Undo", self.do_undo)
        elif i:
            self.edit(lambda: model.remove_chapter(self.p, i))

    def sort(self):
        def go():
            self.p["files"].sort(key=lambda f: model.natural(f["path"]))
            model.settle(self.p)
        self.edit(go)

    def split_at(self, fid, ms, name=None):
        if not model.by_id(self.p["files"], fid):
            return
        i = self.edit(lambda: model.split(self.p, fid, ms, name))
        if i:
            self.toast(f"New chapter at {model.clock(ms)}", "Name it", lambda: (self.select(i), self.rename(i)))
        else:
            self.undo.pop()
            self.undo_b.set_sensitive(bool(self.undo))
            self.toast("There is already a mark here, or the time is outside the file.")
