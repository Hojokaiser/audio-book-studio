"""Finding chapters inside one file."""
from gi.repository import Adw

from ..core import audio, model


class PausesView:
    def find_pauses(self, f):
        g = Adw.PreferencesGroup()
        pause = Adw.SpinRow.new_with_range(0.5, 10, 0.5)
        pause.set_title("Pause of at least")
        pause.set_subtitle("Seconds")
        pause.set_value(2)
        apart = Adw.SpinRow.new_with_range(0, 120, 1)
        apart.set_title("Chapters of at least")
        apart.set_subtitle("Minutes")
        apart.set_value(5)
        g.add(pause)
        g.add(apart)
        d = Adw.AlertDialog(heading="Find pauses", body="Listens to the file and starts a chapter after each long pause.", extra_child=g)
        d.add_response("cancel", "Cancel")
        d.add_response("go", "Find")
        d.set_response_appearance("go", Adw.ResponseAppearance.SUGGESTED)

        def done(found):
            if not found:
                return self.toast("No pauses that long. Try a shorter pause.")

            def go():
                return sum(bool(model.split(self.p, f["id"], ms)) for ms in found)
            self.toast(f"{self.edit(go)} chapters added", "Undo", self.do_undo)

        def answer(_, r):
            if r == "go":
                a, b = pause.get_value(), max(1000, int(apart.get_value() * 60000))
                self.busy("Finding pauses", lambda pr: audio.silences(f["path"], f["duration"], a, b, pr), done)
        d.connect("response", answer)
        d.present(self)
