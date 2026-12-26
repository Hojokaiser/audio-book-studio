"""Exporting the finished book."""
import json
import os

from gi.repository import Gio, Gtk

from ..core import audio


class ExportView:
    def export(self):
        if not self.p["files"]:
            return
        bad = audio.check(self.p)
        if bad:
            return self.message("Not ready yet", "\n".join(bad))
        ext = audio.EXT[audio.plan(self.p)["format"]]
        self.ask_save("Export audiobook", self.book_name() + ext, ext, self.export_to)

    def export_to(self, dest):
        p = json.loads(json.dumps(self.p))

        def done(r):
            pl, marks = r
            how = "" if pl["converted"] else ", without re-encoding"
            self.toast(f"Saved {os.path.basename(dest)} with {len(marks)} chapters{how}", "Show", lambda: self.reveal(dest))
        self.busy("Exporting", lambda pr: audio.export(p, dest, pr), done)

    def reveal(self, path):
        Gtk.FileLauncher(file=Gio.File.new_for_path(path)).open_containing_folder(self, None, None)
