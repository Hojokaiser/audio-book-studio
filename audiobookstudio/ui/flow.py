"""The flow view: files on the left in playing order, a dot on each, and lines to the chapters."""
import gi
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, GObject, Graphene, Gsk, Gtk, Pango

from ..core import audio, model

KIND = {"file": "#3f9bf0", "chapter": "#e8a33d", "new": "#33b27b", "book": "#c061cb", "bad": "#e5484d"}
TOP, SIDE, GAP = 44, 28, 10
FILE_H, HEAD, ROW, CHAP_H, BOOK_H = 54, 40, 28, 46, 40


def color(h, a=1.0):
    c = Gdk.RGBA()
    c.parse(h)
    c.alpha = a
    return c


def rect(x, y, w, h):
    return Graphene.Rect().init(x, y, w, h)


class Flow(Gtk.Widget):
    __gtype_name__ = "AudioBookFlow"
    __gsignals__ = {
        "selected": (GObject.SignalFlags.RUN_FIRST, None, (str,)),
        "opened": (GObject.SignalFlags.RUN_FIRST, None, (str,)),
        "linked": (GObject.SignalFlags.RUN_FIRST, None, (str, str, object)),    # file, part, chapter or "new" or None
        "moved": (GObject.SignalFlags.RUN_FIRST, None, (str, int, object)),        # id, place, book
    }

    def __init__(self):
        super().__init__(hexpand=True, vexpand=True, focusable=True)
        self.p, self.why = model.empty(), {}
        self.sel, self.hover, self.drag, self.mouse = "", None, None, (0, 0)
        self.update_property([Gtk.AccessibleProperty.LABEL], ["Files and their chapters"])
        g = Gtk.GestureDrag()
        g.connect("drag-begin", self.on_begin)
        g.connect("drag-update", self.on_update)
        g.connect("drag-end", self.on_end)
        g.connect("cancel", lambda *_: self.stop())
        self.add_controller(g)
        c = Gtk.GestureClick()
        c.connect("pressed", self.on_click)
        self.add_controller(c)
        m = Gtk.EventControllerMotion()
        m.connect("motion", self.on_motion)
        self.add_controller(m)
        self.refresh()

    def refresh(self):
        """Call after the project changed."""
        self.marks = {}
        for m in model.markers(self.p):
            self.marks.setdefault(m["id"], m)
        self.used = model.used(self.p)
        self.lay(max(620, self.get_width()))       # so new cards have a place before they are drawn
        self.queue_resize()
        self.queue_draw()

    # ------------------------------------------------------------ geometry
    def sections(self):
        """(book or None, its files, its chapters) from top to bottom."""
        out = [(b, [], []) for b in self.p["books"] or [None]]
        at = {b["id"]: i for i, b in enumerate(self.p["books"])}
        for f in self.p["files"]:
            out[at.get(f.get("book"), 0)][1].append(f)
        k = 0
        for c in self.p["chapters"]:
            if c["id"] in self.used:
                k = at.get(self.used[c["id"]][0][0].get("book"), 0)
            out[k][2].append(c)
        return out

    def lay(self, width):
        """Positions of everything: files, dots and chapters."""
        total = max(560, min(width - 2 * SIDE, 1240))
        self.x0 = max(SIDE, (width - total) / 2)
        self.w = total * 0.41
        self.x1 = self.x0 + total - self.w
        self.fy, self.cy, self.by, self.num, self.dots, first = {}, {}, {}, {}, [], {}
        y = cy = TOP
        for b, files, chapters in self.sections():
            top = y
            if b:
                y = cy = top + BOOK_H + 10
            for f in files:
                n = len(f["parts"])
                h = FILE_H if n == 1 else HEAD + ROW * n + 8
                self.fy[f["id"]] = (y, h)
                for k, a in enumerate(f["parts"]):
                    dy = y + (h / 2 if n == 1 else HEAD + ROW * (k + .5))
                    self.dots.append((f["id"], a["id"], self.x0 + self.w, dy, a["chapter"]))
                    if a["chapter"]:
                        first.setdefault(a["chapter"], dy)
                y += h + GAP
            n = 0
            for c in chapters:                  # beside its first file if there is room
                cy = max(cy, first.get(c["id"], 0) - CHAP_H / 2)
                self.cy[c["id"]] = cy
                cy += CHAP_H + 8
                n += c["id"] in self.used
                self.num[c["id"]] = n
            if b:
                y = cy = max(y, cy) + 4
                self.by[b["id"]] = (top, y - top)
                y = cy = y + 16
        self.new_y = cy
        self.tall = max(y, cy + CHAP_H) + 20

    def do_measure(self, way, size):
        if way == Gtk.Orientation.HORIZONTAL:
            return 620, 900, -1, -1
        self.lay(max(620, size))
        return int(self.tall), int(self.tall), -1, -1

    def do_size_allocate(self, w, h, b):
        self.lay(w)

    def do_get_request_mode(self):
        return Gtk.SizeRequestMode.HEIGHT_FOR_WIDTH

    def hit(self, x, y):
        """("dot", file, part), ("file", id), ("chapter", id), ("book", id), ("new",) or None."""
        for f, a, dx, dy, _ in self.dots:
            if abs(dx - x) < 15 and abs(dy - y) < 14:
                return "dot", f, a
        if self.x0 - 12 <= x <= self.x1 + self.w + 12:
            i = next((i for i, (by, _) in self.by.items() if by <= y <= by + BOOK_H), None)
            if i:
                return "book", i
        if self.x0 <= x <= self.x0 + self.w:
            i = next((i for i, (fy, h) in self.fy.items() if fy <= y <= fy + h), None)
            return ("file", i) if i else None
        if self.x1 - 14 <= x <= self.x1 + self.w:
            i = next((i for i, cy in self.cy.items() if cy <= y <= cy + CHAP_H), None)
            return ("chapter", i) if i else ("new",) if self.new_y <= y <= self.new_y + CHAP_H else None
        return None

    def slot(self, kind, y):
        """Where a dragged card would land: (index, y of the line, book)."""
        if kind == "file":
            books = self.p["books"]
            out, last = (0, TOP - 5, books[0]["id"] if books else None), None
            for k, f in enumerate(self.p["files"]):
                b = f.get("book")
                if b != last and b in self.by and y > self.by[b][0] + BOOK_H / 2:
                    out = (k, self.by[b][0] + BOOK_H + 4, b)
                last = b
                fy, h = self.fy[f["id"]]
                if y > fy + h / 2:
                    out = (k + 1, fy + h + 4, b)
            return out
        spots = list(self.by.values()) if kind == "book" else [(cy, CHAP_H) for cy in self.cy.values()]
        n = sum(y > a + h / 2 for a, h in spots)
        return n, spots[n][0] - 5 if n < len(spots) else spots[-1][0] + spots[-1][1] + 4, None

    # ------------------------------------------------------------ input
    def on_begin(self, g, x, y):
        self.grab_focus()
        h = self.hit(x, y)
        self.mouse = (x, y)
        if h and h[0] == "dot":
            self.drag = {"kind": "dot", "file": h[1], "part": h[2], "live": False}
            self.choose(h[1])
        elif h and h[0] in ("file", "chapter", "book"):
            top = {"file": self.fy, "book": self.by}[h[0]][h[1]][0] if h[0] != "chapter" else self.cy[h[1]]
            self.drag = {"kind": h[0], "id": h[1], "grab": y - top, "live": False}
            self.choose(h[1])
        else:
            self.drag = None
            self.choose("")

    def choose(self, i):
        if i != self.sel:
            self.sel = i
            self.emit("selected", i)
        self.queue_draw()

    def on_update(self, g, dx, dy):
        d = self.drag
        if not d:
            return
        if not d["live"] and abs(dx) + abs(dy) > 6:
            d["live"] = True
            d["tick"] = self.add_tick_callback(self.edge_scroll)
        _, sx, sy = g.get_start_point()
        self.mouse = (sx + dx, sy + dy)
        self.queue_draw()

    def edge_scroll(self, *_):
        """Scroll while a card is held near the top or bottom."""
        view = self.get_ancestor(Gtk.ScrolledWindow)
        adj = view and view.get_vadjustment()
        if adj:
            y = self.mouse[1] - adj.get_value()
            by = -min(18, (50 - y) / 3) if y < 50 else min(18, (y - adj.get_page_size() + 50) / 3) \
                if y > adj.get_page_size() - 50 else 0
            old = adj.get_value()
            adj.set_value(old + by)
            if adj.get_value() != old:
                self.mouse = (self.mouse[0], self.mouse[1] + adj.get_value() - old)
                self.queue_draw()
        return True

    def stop(self):
        d, self.drag = self.drag, None
        if d and "tick" in d:
            self.remove_tick_callback(d["tick"])
        self.queue_draw()
        return d

    def on_end(self, g, dx, dy):
        d = self.stop()
        if not d or not d["live"]:
            return
        if d["kind"] == "dot":
            h = self.hit(*self.mouse)
            if h and h[0] in ("file", "dot", "book"):
                return
            self.emit("linked", d["file"], d["part"], h[1] if h and h[0] == "chapter" else "new" if h else None)
        else:
            n, _, book = self.slot(d["kind"], self.mouse[1])
            self.emit("moved", d["id"], n, book)

    def on_click(self, g, n, x, y):
        h = self.hit(x, y)
        if n == 2 and h and h[0] in ("file", "chapter", "book"):
            self.emit("opened", h[1])

    def on_motion(self, c, x, y):
        h = self.hit(x, y)
        self.set_cursor_from_name({"dot": "crosshair", "file": "grab", "chapter": "grab", "book": "grab"}.get(h[0]) if h else None)
        if h != self.hover:
            self.hover = h
            self.queue_draw()

    # ------------------------------------------------------------ drawing
    def text(self, s, txt, x, y, w, col, bold=False, size=10, right=False):
        lay = self.create_pango_layout(txt)
        lay.set_font_description(Pango.FontDescription.from_string(f"Sans {'Bold ' if bold else ''}{size}"))
        lay.set_width(int(max(1, w) * Pango.SCALE))
        lay.set_ellipsize(Pango.EllipsizeMode.END)
        if right:
            lay.set_alignment(Pango.Alignment.RIGHT)
        s.save()
        s.translate(Graphene.Point().init(x, y - lay.get_pixel_size()[1] / 2))
        s.append_layout(lay, col)
        s.restore()

    def curve(self, s, a, b, col, width, dash=False):
        k = max(40, abs(b[0] - a[0]) * 0.45)
        pb = Gsk.PathBuilder()
        pb.move_to(*a)
        pb.cubic_to(a[0] + k, a[1], b[0] - k, b[1], b[0], b[1])
        st = Gsk.Stroke.new(width)
        st.set_line_cap(Gsk.LineCap.ROUND)
        if dash:
            st.set_dash([7, 7])
        s.append_stroke(pb.to_path(), st, col)

    def dot(self, s, x, y, r, col):
        pb = Gsk.PathBuilder()
        pb.add_circle(Graphene.Point().init(x, y), r)
        s.append_fill(pb.to_path(), Gsk.FillRule.WINDING, col)

    def box(self, s, x, y, w, h, bg, edge=None, r=10, shadow=True):
        rr = Gsk.RoundedRect()
        rr.init_from_rect(rect(x, y, w, h), r)
        if shadow:
            s.append_outset_shadow(rr, color("#000000", 0.22), 0, 2, 0, 7)
        s.push_rounded_clip(rr)
        s.append_color(bg, rect(x, y, w, h))
        if edge:
            s.append_color(edge, rect(x, y, 6, h))
        s.pop()
        return rr

    def do_snapshot(self, s):
        width, height = self.get_width(), self.get_height()
        dark = self.get_color().red > 0.5
        bg, card, fg = ("#1d1e22", "#2b2d33", "#f2f2f2") if dark else ("#eceef2", "#ffffff", "#22252b")
        s.append_color(color(bg), rect(0, 0, width, height))
        view = self.get_ancestor(Gtk.ScrolledWindow)
        adj = view and view.get_vadjustment()
        lo, hi = (adj.get_value() - 80, adj.get_value() + adj.get_page_size() + 80) if adj else (0, height)
        d = self.drag if self.drag and self.drag["live"] else None
        drop = self.hit(*self.mouse) if d and d["kind"] == "dot" else None

        self.text(s, "FILES, IN PLAYING ORDER", self.x0, 24, self.w, color(fg, 0.6), True, 8)
        self.text(s, "CHAPTERS", self.x1, 24, self.w, color(fg, 0.6), True, 8)

        for i, (b, files, _) in enumerate(self.sections(), 1):
            if b and self.by[b["id"]][0] < hi and sum(self.by[b["id"]]) > lo:
                y, h = self.by[b["id"]]
                s.push_opacity(0.35 if d and d.get("id") == b["id"] else 1)
                self.book(s, b, i, files, y, h, fg)
                s.pop()

        # lines first, the ones in focus on top
        focus = self.hover[1] if self.hover and len(self.hover) > 1 else self.sel
        for top in (False, True):
            for f, a, x, y, c in self.dots:
                if not c or (d and d.get("part") == a):
                    continue
                lit = focus in (f, c)
                b = (self.x1, self.cy[c] + CHAP_H / 2)
                if lit != top or max(y, b[1]) < lo or min(y, b[1]) > hi:
                    continue
                self.curve(s, (x, y), b, color(KIND["chapter"], 1 if lit else 0.3 if focus else 0.75), 3 if lit else 2)

        for f in self.p["files"]:
            y, h = self.fy[f["id"]]
            if y + h > lo and y < hi:
                s.push_opacity(0.35 if d and d.get("id") == f["id"] else 1)
                self.file(s, f, self.x0, y, h, card, fg)
                s.pop()
        for k, c in enumerate(self.p["chapters"]):
            y = self.cy[c["id"]]
            if y + CHAP_H > lo and y < hi:
                s.push_opacity(0.35 if d and d.get("id") == c["id"] else 1)
                self.chapter(s, c, y, card, fg, drop == ("chapter", c["id"]))
                s.pop()
        if self.p["files"]:
            on = drop == ("new",)
            rr = self.box(s, self.x1, self.new_y, self.w, CHAP_H, color(KIND["new"], 0.35 if on else 0.08), shadow=False)
            s.append_border(rr, [1.5] * 4, [color(KIND["new"], 1 if on or d and d["kind"] == "dot" else 0.45)] * 4)
            self.text(s, "+  Drop a dot here for a new chapter", self.x1 + 20, self.new_y + CHAP_H / 2, self.w - 30, color(fg, 0.8), False, 9)

        for f, a, x, y, c in self.dots:
            if lo < y < hi:
                hot = self.hover == ("dot", f, a) or (d and d.get("part") == a)
                self.dot(s, x, y, 9 if hot else 7, color(fg))
                self.dot(s, x, y, 7 if hot else 5.5, color(KIND["chapter"] if c else KIND["bad"]))

        if d and d["kind"] == "dot":
            x, y = next((x, y) for _, a, x, y, _ in self.dots if a == d["part"])
            self.curve(s, (x, y), self.mouse, color(fg), 3, True)
        elif d:
            whole = d["kind"] == "book"
            x = self.x1 if d["kind"] == "chapter" else self.x0
            line = self.slot(d["kind"], self.mouse[1])[1]
            s.append_color(color(KIND[d["kind"]]), rect(x, line - 1.5, self.x1 + self.w - self.x0 if whole else self.w, 3))
            y = self.mouse[1] - d["grab"]
            s.push_opacity(0.85)
            if whole:
                b = model.by_id(self.p["books"], d["id"])
                self.box(s, self.x0 + 10, y, self.w, BOOK_H, color(card), color(KIND["book"]))
                self.text(s, b["name"], self.x0 + 46, y + BOOK_H / 2, self.w - 60, color(fg), True, 11)
            elif d["kind"] == "file":
                self.file(s, model.by_id(self.p["files"], d["id"]), x + 10, y, self.fy[d["id"]][1], card, fg)
            else:
                self.chapter(s, model.by_id(self.p["chapters"], d["id"]), y, card, fg, False)
            s.pop()

    def grip(self, s, x, y, fg):
        for i in range(6):
            self.dot(s, x + 6 * (i % 2), y + 6 * (i // 2), 1.6, color(fg, 0.4))

    def book(self, s, b, n, files, y, h, fg):
        x, w = self.x0 - 14, self.x1 + self.w - self.x0 + 28
        rr = self.box(s, x, y, w, h, color(fg, 0.05), r=14, shadow=False)
        s.push_rounded_clip(rr)
        s.append_color(color(KIND["book"], 0.38), rect(x, y, w, BOOK_H))
        s.pop()
        self.grip(s, x + 17, y + 14, fg)
        self.text(s, str(n), x + 34, y + BOOK_H / 2, 26, color(fg, 0.7), True, 11, True)
        self.text(s, b["name"] or "No name", x + 72, y + BOOK_H / 2, w - 200, color(fg), True, 11)
        self.text(s, model.clock(sum(f["duration"] for f in files)), x + w - 110, y + BOOK_H / 2, 92, color(fg, 0.8), False, 9, True)
        if self.sel == b["id"]:
            s.append_border(rr, [2.5] * 4, [color(KIND["book"])] * 4)

    def file(self, s, f, x, y, h, card, fg):
        w, one = self.w, len(f["parts"]) == 1
        rr = self.box(s, x, y, w, h, color(card), color(KIND["file"]))
        self.grip(s, x + 17, y + 21, fg)
        name = f["path"].replace("\\", "/").rsplit("/", 1)[-1]
        why = self.why.get(f["id"])
        self.text(s, name, x + 36, y + 18, w - 116, color(fg), True, 10)
        self.text(s, model.clock(f["duration"]), x + w - 84, y + 18, 62, color(fg, 0.75), False, 9, True)
        self.text(s, audio.describe(f), x + 36, y + 37, w * 0.6 - 36, color(fg, 0.6), False, 8)
        self.text(s, "will be converted" if why else "copied as it is", x + w * 0.6, y + 37, w * 0.4 - 22,
                  color(KIND["chapter"] if why else KIND["new"]), False, 8, True)
        if not one:
            for k, a in enumerate(f["parts"]):
                ry = y + HEAD + ROW * (k + .5) + 4
                c = model.by_id(self.p["chapters"], a["chapter"])
                self.text(s, model.clock(a["start"]), x + 36, ry, 70, color(fg, 0.65), False, 9)
                self.text(s, c["name"] if c else "No chapter mark", x + 106, ry, w - 130, color(fg, 0.9), False, 9)
        if self.sel == f["id"]:
            s.append_border(rr, [2.5] * 4, [color(KIND["file"])] * 4)

    def chapter(self, s, c, y, card, fg, drop):
        x, w, m = self.x1, self.w, self.marks.get(c["id"])
        rr = self.box(s, x, y, w, CHAP_H, color(card), color(KIND["chapter"], 1 if m else 0.35))
        if drop:
            s.append_color(color(KIND["chapter"], 0.3), rect(x, y, w, CHAP_H))
        n = self.num.get(c["id"], 0)
        self.text(s, str(n) if m else "–", x + 14, y + CHAP_H / 2, 30, color(fg, 0.55), True, 9, True)
        self.text(s, c["name"] or "No name", x + 54, y + (16 if m else CHAP_H / 2), w - (70 if m else 190),
                  color(fg, 1 if m and c["name"] else 0.55), True, 10)
        if m:
            k = len(self.used[c["id"]])
            self.text(s, f"starts {model.clock(m['start'])}   lasts {model.clock(m['end'] - m['start'])}" +
                      (f"   {k} parts" if k > 1 else ""), x + 54, y + 33, w - 70, color(fg, 0.6), False, 8)
        else:
            self.text(s, "not used", x + w - 120, y + CHAP_H / 2, 104, color(fg, 0.55), False, 8, True)
        self.dot(s, x, y + CHAP_H / 2, 6.5, color(fg))
        self.dot(s, x, y + CHAP_H / 2, 5, color(KIND["chapter"] if m else card))
        if self.sel == c["id"]:
            s.append_border(rr, [2.5] * 4, [color(KIND["chapter"])] * 4)
