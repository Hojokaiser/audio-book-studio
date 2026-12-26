"""Messages, the progress window, undo, and keeping every view up to date."""
import json
import os
import threading

from gi.repository import Adw, GLib, Gtk

from ..core import audio, model
from .widgets import NAME, esc


class Shell:
    def toast(self, text, label=None, fn=None):
        t = Adw.Toast(title=esc(text), timeout=8 if label else 4)
        if label:
            t.set_button_label(label)
            t.connect("button-clicked", lambda *_: fn())
        self.toasts.add_toast(t)

    def message(self, title, body):
        d = Adw.AlertDialog(heading=title, body=body)
        d.add_response("ok", "OK")
        d.present(self)

    def busy(self, title, work, done):
        """Run work(progress) in the background behind a progress window. done(result) runs at the end."""
        bar = Gtk.ProgressBar(show_text=True, text="Starting", ellipsize=3)
        d = Adw.AlertDialog(heading=title, extra_child=bar)
        d.add_response("cancel", "Cancel")
        d.set_can_close(False)
        state = {"stop": False, "last": 0}
        d.connect("response", lambda *_: state.update(stop=True))
        d.present(self)

        def show(f, text):
            bar.set_fraction(max(0, min(1, f)))
            bar.set_text(text)

        def progress(f, text):
            if state["stop"]:
                raise audio.Cancelled
            now = GLib.get_monotonic_time()
            if now - state["last"] > 60000:
                state["last"] = now
                GLib.idle_add(show, f, text)

        def finish(result, err):
            d.force_close()
            if err:
                self.message(f"{title} did not finish", err)
            elif result is not None:
                done(result)

        def run():
            try:
                result, err = work(progress), None
            except audio.Cancelled:
                result, err = None, None
            except Exception as e:      # show it instead of a window that never closes
                result, err = None, str(e) or type(e).__name__
            GLib.idle_add(finish, result, err)
        threading.Thread(target=run, daemon=True).start()

    def push(self):
        self.undo.append(json.dumps(self.p))
        del self.undo[:-60]
        self.redo.clear()

    def swap(self, a, b):
        if a:
            b.append(json.dumps(self.p))
            self.p = json.loads(a.pop())
            self.changed()

    def do_undo(self):
        self.swap(self.undo, self.redo)

    def do_redo(self):
        self.swap(self.redo, self.undo)

    def edit(self, fn):
        self.push()
        r = fn()
        self.changed()
        return r

    def changed(self, rebuild=True, fresh=False):
        """Bring every view in line with the project. rebuild=False while typing in a panel."""
        self.dirty = not fresh
        if not model.by_id(self.p["files"] + self.p["chapters"] + self.p["books"], self.sel):
            self.sel = ""
        self.flow.p, self.flow.sel, self.flow.why = self.p, self.sel, audio.plan(self.p)["why"]
        self.flow.refresh()
        self.pages.set_visible_child_name("main" if self.p["files"] else "empty")
        self.undo_b.set_sensitive(bool(self.undo))
        self.redo_b.set_sensitive(bool(self.redo))
        self.export_b.set_sensitive(bool(self.p["files"]))
        self.set_title(("• " if self.dirty else "") + (os.path.basename(self.path) if self.path else NAME))
        if rebuild:
            self.rebuild_side()
            self.tag_page.set_child(self.tag_view())
