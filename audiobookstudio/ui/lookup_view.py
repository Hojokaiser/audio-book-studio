"""Searching for a book and choosing what to take from it."""
import json
import threading
from concurrent.futures import ThreadPoolExecutor

from gi.repository import Adw, GLib, Gdk, Gio, Gtk

from ..core import audio, encoders, lookup, model
from .widgets import button, esc


class LookupView:
    def look_up(self, book=None):
        """Search for the book, then choose what to take from the edition found."""
        book = self.scope(book)
        files = model.files_of(self.p, book)
        total = sum(f["duration"] for f in files)
        title, author = lookup.guess(files)
        if not book:
            title, author = self.p["tags"].get("title") or title, self.p["tags"].get("author") or author
        d = Adw.Dialog(title="Look up book", content_width=640, content_height=680)
        nav = Adw.NavigationView()
        d.set_child(nav)
        page = Adw.PreferencesPage()
        g = Adw.PreferencesGroup(description="Searches Audible and LibriVox for editions, and Open Library for printed chapter "
                                 "names. Only what you type here is sent, never your files.")
        te, ae = Adw.EntryRow(title="Title", text=title), Adw.EntryRow(title="Author, can be left empty", text=author)
        stores = list(lookup.STORES)
        store = Adw.ComboRow(title="Audible store", model=Gtk.StringList.new(list(lookup.STORES.values())),
                             selected=stores.index(encoders.setting("store", "com")) if encoders.setting("store", "com") in stores else 0)
        for x in (te, ae, store):
            g.add(x)
        go = button("system-search-symbolic", None, lambda: find(), "Search", ["suggested-action", "pill"])
        go.set_halign(Gtk.Align.CENTER)
        go.set_margin_top(12)
        g.add(go)
        page.add(g)
        state = {"n": 0, "group": None, "open": True, "results": [], "page": None}
        d.connect("closed", lambda *_: state.update(open=False))

        def background(work, then):
            state["n"] += 1
            n = state["n"]

            def run():
                try:
                    r = work()
                except Exception as e:      # shown to the user below
                    r = e
                GLib.idle_add(lambda: state["open"] and n == state["n"] and then(r) and False)
            threading.Thread(target=run, daemon=True).start()

        def show(title, rows, desc=None):
            if state["group"]:
                page.remove(state["group"])
            state["group"] = Adw.PreferencesGroup(title=title, description=desc)
            for r in rows:
                state["group"].add(r)
            page.add(state["group"])

        def find():
            if not te.get_text().strip():
                return te.grab_focus()
            key = stores[store.get_selected()]
            encoders.setting("store", key, True)
            a = te.get_text(), ae.get_text(), key, total
            show("Searching…", [])
            go.set_sensitive(False)
            background(lambda: lookup.search(*a), found)

        def found(r):
            go.set_sensitive(True)
            if isinstance(r, Exception):
                return show("The search did not work", [], esc(str(r)))
            state["results"], bad = r
            rows = []
            for x in state["results"]:
                t, fits = x["tags"], lookup.same(x["length"], total)
                row = Adw.ActionRow(title=esc(t["title"] + (f": {x['subtitle']}" if x["subtitle"] else "")), title_lines=2, subtitle_lines=3,
                                    activatable=True, subtitle=esc("\n".join(y for y in (
                                        t["author"], f"Read by {t['narrator']}" if t["narrator"] else "",
                                        f"{x['source']}, {model.clock(x['length'])[:-3]} h" + (", as long as your files" if fits else "")) if y)))
                pic = Gtk.Image(icon_name="audio-x-generic-symbolic", pixel_size=56)
                row.add_prefix(pic)
                x["pic"] = pic
                if fits:
                    row.add_suffix(Gtk.Image(icon_name="object-select-symbolic", css_classes=["success"], tooltip_text="As long as your files"))
                row.add_suffix(Gtk.Image(icon_name="go-next-symbolic"))
                row.connect("activated", lambda _, x=x: choose(x))
                rows.append(row)
            show(f"{len(rows)} edition{'s' * (len(rows) != 1)}" if rows else "Nothing found", rows, esc(
                "\n".join(bad + ([f"Your files are {model.clock(total)[:-3]} h long. Choose the edition you have."] if rows else
                                 [] if bad else ["Check the spelling, or try another store."]))))
            pics = [(x["pic"], x["thumb"]) for x in state["results"] if x.get("thumb")]

            def one(p):
                try:
                    got = lookup.picture(p[1])
                    tex = got and Gdk.Texture.new_from_bytes(GLib.Bytes.new(got[0]))
                except (OSError, ValueError, GLib.Error):
                    return
                if tex:
                    GLib.idle_add(lambda: p[0].set_from_paintable(tex))

            def all_pics():
                with ThreadPoolExecutor(4) as pool:
                    list(pool.map(one, pics))
            threading.Thread(target=all_pics, daemon=True).start()

        def choose(x):
            wait = Adw.StatusPage(title="Getting the chapters", child=Gtk.Spinner(spinning=True, width_request=32, height_request=32))
            nav.push(self.nav_page(x["tags"]["title"], wait))

            def work():
                r = lookup.details(x)
                try:
                    got = lookup.picture(x.get("cover"))
                    r["cover"] = audio.keep_cover(*got) if got else None
                except (OSError, ValueError):
                    r["cover"] = None
                return r

            def then(r):
                if isinstance(r, Exception):
                    nav.pop()
                    return self.message("Could not get this book", str(r))
                state["page"] = self.edition(x, r, book, d.close)
                nav.get_visible_page().get_child().set_content(state["page"])
            background(work, then)
        for e in (te, ae):
            e.connect("entry-activated", lambda *_: find())
        nav.add(self.nav_page("Look up book", page))
        d.present(self)
        if title:
            find()
        else:
            te.grab_focus()
        return d, state, choose

    @staticmethod
    def nav_page(title, child):
        view = Adw.ToolbarView(content=child)
        view.add_top_bar(Adw.HeaderBar())
        return Adw.NavigationPage(title=title or "Book", child=view)

    def edition(self, x, r, book, close):
        """What was found, with a preview of the result, and a button to use it."""
        t, lists, total = x["tags"], r["lists"], sum(f["duration"] for f in model.files_of(self.p, book))
        now = len(model.chapters_of(self.p, book))
        page = Adw.PreferencesPage()
        g = Adw.PreferencesGroup()
        head = Gtk.Box(spacing=16)
        if r["cover"]:
            head.append(Gtk.Picture(file=Gio.File.new_for_path(r["cover"]), width_request=130, height_request=130,
                                    content_fit=Gtk.ContentFit.CONTAIN, can_shrink=True, alternative_text="Cover picture"))
        info = [f"<b>{esc(t['title'])}</b>", esc(t["author"])] + ([f"Read by {esc(t['narrator'])}"] if t["narrator"] else []) + \
            ([esc(t["series"] + (f", book {t['part']}" if t.get("part") else ""))] if t.get("series") else []) + \
            [esc(", ".join(y for y in (t.get("publisher"), t.get("year"), model.clock(r["length"])[:-3] + " h") if y))]
        head.append(Gtk.Label(label="\n".join(info), use_markup=True, wrap=True, xalign=0, hexpand=True))
        g.add(head)
        page.add(g)

        g = Adw.PreferencesGroup(title="Use")
        extra = book and len(self.p["books"]) > 1
        tags = Adw.SwitchRow(title="Book name" if extra else "Title, author, reader and other tags", active=True)
        pic = Adw.SwitchRow(title="Cover", active=bool(r["cover"]) and not (extra and self.p["cover"]), sensitive=bool(r["cover"]))
        chs = Adw.SwitchRow(title="Chapters", active=bool(lists), sensitive=bool(lists),
                            subtitle="" if lists else "No source has the chapters of this edition")
        for y in (tags, pic, chs):
            g.add(y)
        first = lookup.best(lists, now)
        names = Adw.ComboRow(title="Chapter names from", model=Gtk.StringList.new([l for l, _, _ in lists]))
        how = Adw.ComboRow(title="Chapter starts", model=Gtk.StringList.new(["Keep mine", "From this edition"]))
        g.add(names)
        g.add(how)
        page.add(g)
        near = lookup.same(r["length"], total)
        prev = {"g": None, "p": None, "busy": True}

        def fitting(marks):
            """Without the credits if that makes the numbers agree."""
            bare = [m for m in marks if not lookup.CREDITS.match(m["name"])]
            return bare if len(marks) != now and len(bare) == now else marks

        def way():
            _, marks, timed = lists[names.get_selected()]
            how.set_sensitive(timed)
            how.set_selected(int(timed and len(fitting(marks)) != now and (near or now < 2)))

        def result():
            p = json.loads(json.dumps(self.p))
            if chs.get_active():
                _, marks, timed = lists[names.get_selected()]
                if how.get_selected() == 1 and timed:
                    # shops put a jingle in front; leave its time out if the files are nearer to the length without it
                    cut = r["intro"] if abs(r["length"] - r["intro"] - total) < abs(r["length"] - total) else 0
                    model.place(p, [{**m, "start": max(0, m["start"] - cut)} for m in marks], book)
                else:
                    model.rename_all(p, [m["name"] for m in fitting(marks)], book)
            if tags.get_active():
                if extra:
                    model.by_id(p["books"], book)["name"] = t["title"]
                else:
                    p["tags"].update({k: v for k, v in t.items() if v})
                    if x["source"] == "Audible":
                        p["more"] = [m for m in p["more"] if m["name"].upper() != "ASIN"] + [{"name": "ASIN", "value": x["id"]}]
                    if book:
                        model.by_id(p["books"], book)["name"] = t["title"]
            if pic.get_active() and r["cover"]:
                p["cover"] = r["cover"]
            return p

        def update(*_):
            if prev["busy"]:
                return
            names.set_visible(chs.get_active())
            how.set_visible(chs.get_active())
            if prev["g"]:
                page.remove(prev["g"])
            prev["p"] = p = result()
            ms = [m for m in model.markers(p) if not book or m["book"] == book]
            notes = []
            if chs.get_active():
                n = len(fitting(lists[names.get_selected()][1]))
                if how.get_selected() == 1:
                    if not near:
                        notes.append(f"This edition is {model.clock(r['length'])} long, but your files are {model.clock(total)}. "
                                     "The chapters will probably start in the wrong places.")
                    else:
                        notes.append("The times come from this edition, so play a few starts to check them.")
                elif n != now:
                    notes.append(f"There are {n} names for your {now} chapters, so they may not fit.")
            prev["g"] = Adw.PreferencesGroup(title=f"Result: {len(ms)} chapter{'s' * (len(ms) != 1)}", description=esc(" ".join(notes)) or None)
            start = ms[0]["start"] if ms else 0
            for m in ms[:300]:
                row = Adw.ActionRow(title=esc(m["name"]), title_lines=1)
                row.add_prefix(Gtk.Label(label=model.clock(m["start"] - start), css_classes=["numeric", "dim-label"], width_chars=8, xalign=0))
                prev["g"].add(row)
            page.add(prev["g"])
        if lists:
            names.set_selected(first)
            way()
        names.connect("notify::selected", lambda *_: (prev.update(busy=True), way(), prev.update(busy=False), update()))
        how.connect("notify::selected", update)
        for y in (tags, pic, chs):
            y.connect("notify::active", update)
        prev["busy"] = False
        update()

        def use():
            def go():
                self.p = prev["p"]
            self.edit(go)
            close()
            self.toast(f"“{t['title']}” is set up", "Undo", self.do_undo)
        bar = Gtk.ActionBar()
        bar.pack_end(button(None, None, use, "Use this", ["suggested-action"]))
        view = Adw.ToolbarView(content=page)
        view.add_bottom_bar(bar)
        view.parts = {"names": names, "how": how, "use": use, "tags": tags, "pic": pic, "chs": chs, "now": prev}
        return view
