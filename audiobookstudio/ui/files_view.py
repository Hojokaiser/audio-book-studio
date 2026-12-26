"""Adding audio, and opening and saving projects."""
import json
import os
from concurrent.futures import ThreadPoolExecutor

from gi.repository import Adw, GLib, Gio, Gtk

from ..core import audio, model
from .widgets import PROJECT


class FilesView:
    def pick(self, title, kind, exts, fn, many=False):
        filt = Gtk.FileFilter(name=kind)
        for e in exts or ():
            filt.add_suffix(e)
        if not exts:
            filt.add_pattern("*")
        l = Gio.ListStore.new(Gtk.FileFilter)
        l.append(filt)
        d = Gtk.FileDialog(title=title, filters=l)

        def done(d, res):
            try:
                if many:
                    got = d.open_multiple_finish(res)
                    got = [got.get_item(i).get_path() for i in range(got.get_n_items())]
                else:
                    got = d.open_finish(res).get_path()
            except GLib.Error:
                return
            fn(got)
        (d.open_multiple if many else d.open)(self, None, done)

    def add(self, as_book=False):
        self.pick("Add the next book" if as_book else "Add audio files", "Audio", audio.EXTS,
                  lambda paths: self.load(paths, as_book), True)

    def add_folder(self, as_book=False):
        def done(d, res):
            try:
                path = d.select_folder_finish(res).get_path()
            except GLib.Error:
                return
            self.load([path], as_book)
        Gtk.FileDialog(title="Add a folder").select_folder(self, None, done)

    def load(self, paths, as_book=False):
        """Add audio, or open a project if one was dropped."""
        if len(paths) == 1 and paths[0].endswith(PROJECT):
            return self.guard(lambda: self.open_path(paths[0]))

        def work(progress):
            files, good, bad = audio.find(paths), [], []

            def one(path):
                try:
                    return audio.probe(path)
                except (audio.AudioError, KeyError, ValueError, OSError) as e:
                    return f"{os.path.basename(path)}: {e}"
            with ThreadPoolExecutor(min(4, os.cpu_count() or 1)) as pool:
                try:
                    for i, r in enumerate(pool.map(one, files), 1):
                        progress(i / len(files), f"{i} of {len(files)}")
                        (bad if isinstance(r, str) else good).append(r)
                except audio.Cancelled:
                    pool.shutdown(cancel_futures=True)
                    raise
            return good, bad

        def done(r):
            good, bad = r
            if good:
                first, n = not self.p["files"], len(self.p["books"])
                self.edit(lambda: model.add_files(self.p, good, as_book))
                new = [b for b in self.p["books"] if any(f["book"] == b["id"] for f in good)]
                if not bad and (first and not new or as_book and len(new) == 1 and len(self.p["books"]) > n):
                    self.ask_chapters(new[0]["id"] if new else None)
                if len(self.p["books"]) > 1:
                    self.toast(f"{len(self.p['books'])} books. Drag them by the title to change the order.")
            if bad:
                self.message(f"{len(bad)} file{'s' * (len(bad) > 1)} could not be read", "\n".join(bad[:10]) +
                             (f"\nand {len(bad) - 10} more" if len(bad) > 10 else ""))
            elif not good:
                self.toast("No audio files found")
        self.busy("Reading files", work, done)

    def open(self):
        self.guard(lambda: self.pick("Open a project", "Audiobook projects", [PROJECT[1:]], self.open_path))

    def open_path(self, path):
        try:
            with open(path, encoding="utf-8") as f:
                p = {**model.empty(), **json.load(f)}
            p["out"] = {**model.empty()["out"], **p["out"]}
            model.settle(p)
            audio.plan(p), model.markers(p)             # fails here, not later, if the file is damaged
        except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError):
            return self.message("Could not open this project", os.path.basename(path))
        self.player.stop()
        self.p, self.path, self.sel = p, path, ""
        self.undo.clear()
        self.redo.clear()
        self.changed(fresh=True)

    def save(self, then=None):
        def write(path):
            try:
                with open(path + ".tmp", "w", encoding="utf-8") as f:
                    json.dump(self.p, f, indent=1, ensure_ascii=False)
                os.replace(path + ".tmp", path)
            except OSError as e:
                return self.message("Could not save", str(e))
            self.path = path
            self.changed(False, fresh=True)
            self.toast("Project saved")
            if then:
                then()
        if self.path:
            return write(self.path)
        self.ask_save("Save project", self.book_name() + PROJECT, PROJECT, write)

    def book_name(self):
        s = self.p["tags"].get("title") or "Audiobook"
        return "".join("-" if c in '/\\:*?"<>|' or ord(c) < 32 else c for c in s).strip(" .") or "Audiobook"

    def ask_save(self, title, name, ext, fn):
        d = Gtk.FileDialog(title=title, initial_name=name)
        if self.p["files"]:
            folder = os.path.dirname(self.path or self.p["files"][0]["path"])
            if os.path.isdir(folder):
                d.set_initial_folder(Gio.File.new_for_path(folder))

        def done(d, res):
            try:
                f = d.save_finish(res).get_path()
            except GLib.Error:
                return
            fn(f if f.lower().endswith(ext) else f + ext)
        d.save(self, None, done)

    def guard(self, fn):
        """Run fn, but offer to save unsaved work first."""
        if not self.dirty or not self.p["files"]:
            return fn()
        d = Adw.AlertDialog(heading="Save changes?", body="Your book has changes that are not saved as a project.")
        for i, l in (("cancel", "Cancel"), ("discard", "Discard"), ("save", "Save")):
            d.add_response(i, l)
        d.set_response_appearance("discard", Adw.ResponseAppearance.DESTRUCTIVE)
        d.set_response_appearance("save", Adw.ResponseAppearance.SUGGESTED)
        d.connect("response", lambda _, r: fn() if r == "discard" else self.save(fn) if r == "save" else None)
        d.present(self)

    def on_close(self, *_):
        if self.closing or not self.dirty or not self.p["files"]:
            self.player.stop()
            return False

        def go():
            self.closing = True
            self.close()
        self.guard(go)
        return True
