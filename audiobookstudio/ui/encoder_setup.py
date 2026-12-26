"""Letting the user bring their own encoder, notice included."""
from gi.repository import Adw, Gtk

from ..core import encoders
from ..host import WINDOWS
from .widgets import button, esc


class EncoderSetup:
    def pick_encoder(self, key):
        if key == self.p["out"]["encoder"]:
            return

        def use():
            self.edit(lambda: self.p["out"].__setitem__("encoder", key))
        tool = encoders.CHOICES[key][1]
        if tool and not encoders.path(tool):
            self.set_up(tool, use)
            self.rebuild_side()             # shows the old choice until the program is set up
        else:
            use()

    def set_up(self, tool, then):
        """The notice first, then the user picks the program file."""
        t = encoders.TOOLS[tool]
        d = Adw.AlertDialog(heading=f"Use your own {t['name']}", prefer_wide_layout=True)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        box.append(Gtk.Label(label=encoders.notice(tool), wrap=True, xalign=0, max_width_chars=62, selectable=True, can_focus=False))
        box.append(Gtk.LinkButton(uri=t["site"], label=f"About {t['name']} and its licence", halign=Gtk.Align.START))
        d.set_extra_child(box)
        d.add_response("cancel", "Cancel")
        d.add_response("ok", f"I agree, choose {t['file'] if WINDOWS else t['name']}…")
        d.set_response_appearance("ok", Adw.ResponseAppearance.SUGGESTED)

        def chosen(path):
            try:
                v = encoders.choose(tool, path)
            except (encoders.EncoderError, OSError) as e:
                return self.message(f"{t['name']} was not set up", str(e))
            self.toast(f"{t['name']} {v} is ready")
            then()
        d.connect("response", lambda _, r: r == "ok" and self.pick(
            f"Choose {t['name']}", "Programs", ["exe"] if WINDOWS else None, chosen))
        d.present(self)
        return d, chosen

    def own_encoders(self):
        d = Adw.PreferencesDialog(title="Your own encoders", content_width=520, content_height=420)
        page = Adw.PreferencesPage()
        g = Adw.PreferencesGroup(description="These programs are not part of Audio Book Studio. If you have them, you can use "
                                 "them for M4B books. Everything else is encoded with FFmpeg.")
        for tool, t in encoders.TOOLS.items():
            path = encoders.path(tool)
            r = Adw.ActionRow(title=t["name"], subtitle=esc(path or "Not set up"), subtitle_lines=2)

            def again():
                d.close()
                self.rebuild_side()
            r.add_suffix(button(None, None, lambda tool=tool: (d.close(), self.set_up(tool, self.rebuild_side)), "Change…" if path else "Choose…"))
            if path:
                r.add_suffix(button("user-trash-symbolic", "Stop using it. The program itself is not deleted.",
                                    lambda tool=tool: (encoders.forget(tool), again()), css=["flat"]))
            g.add(r)
        page.add(g)
        d.add(page)
        d.present(self)
        return d
