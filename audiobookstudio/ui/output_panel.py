"""The side panel for format, quality and hints."""
import os

from gi.repository import Adw, Gtk

from ..core import audio, encoders, model
from .widgets import button, esc

BITRATES = [0, 32, 48, 64, 96, 128, 192, 256]


class OutputPanel:
    def book_panel(self, group):
        p, out = self.p, self.p["out"]
        if not p["files"]:
            return
        head, detail = audio.summary(p)
        pl = audio.plan(p)
        g = group("Output")
        r = Adw.ActionRow(title=head, subtitle=esc(detail), subtitle_lines=0)
        im = Gtk.Image(icon_name="dialog-information-symbolic" if pl["converted"] else "object-select-symbolic")
        im.add_css_class("accent" if pl["converted"] else "success")
        r.add_prefix(im)
        g.add(r)
        keys = ["auto"] + list(audio.FORMATS)
        names = [f"Automatic ({audio.EXT[audio.plan({**p, 'out': {**out, 'format': 'auto'}})['format']]})"] + list(audio.FORMATS.values())

        def put(k, v):
            if out[k] != v:
                self.edit(lambda: out.__setitem__(k, v))
        self.combo(g, "Format", names, keys.index(out["format"]), lambda i: put("format", keys[i]))
        sw = Adw.SwitchRow(title="Keep original sound", subtitle="Never re-encodes a file that already fits", active=out["copy"])
        sw.connect("notify::active", lambda *_: put("copy", sw.get_active()))
        g.add(sw)
        if pl["format"] == "m4b" and pl["converted"]:
            keys_e = list(encoders.CHOICES)
            tool = encoders.CHOICES[out["encoder"]][1]
            sub = "Can only be used when every file is converted" if out["encoder"] != pl["encoder"] == "ffmpeg" else \
                f"Your {tool} is not set up yet" if tool and not encoders.path(tool) else None
            self.combo(g, "Encoder", [n for n, _ in encoders.CHOICES.values()], keys_e.index(out["encoder"]),
                       lambda i: self.pick_encoder(keys_e[i]), sub)
            r = Adw.ActionRow(title="Your own encoders", subtitle="Use fdkaac or exhale from your computer")
            r.add_suffix(button(None, None, self.own_encoders, "Set up…"))
            g.add(r)
        if not pl["copied"] and pl["encoder"] == "exhale":
            ks = list(encoders.PRESETS)
            self.combo(g, "Quality", [f"Preset {k}, {v} kbit/s stereo" for k, v in encoders.PRESETS.items()],
                       ks.index(out["preset"]), lambda i: put("preset", ks[i]), "Mono needs about half")
        elif not pl["copied"] and pl["format"] != "mka":
            self.combo(g, "Quality", ["Automatic"] + [f"{b} kbit/s" for b in BITRATES[1:]],
                       BITRATES.index(out["bitrate"]), lambda i: put("bitrate", BITRATES[i]))
        if not pl["copied"] and pl["format"] != "mka":
            mono = Adw.SwitchRow(title="Mono", subtitle="Half the size, fine for one voice", active=out["mono"])
            mono.connect("notify::active", lambda *_: put("mono", mono.get_active()))
            g.add(mono)
        if p["books"]:
            g = group("Books in this file", "Most players show one flat list, so the book can be part of each chapter name. "
                      "MP3 also stores the levels, for players that show them.")
            how = ["prefix", "first", "plain"]
            one = p["books"][0]["name"] or "Book"
            self.combo(g, "Shown as", [f"{one}: Chapter 1", "Book on its first chapter", "Chapter name only"],
                       how.index(out["names"]), lambda i: put("names", how[i]))
        odd = [f for f in p["files"] if pl["why"][f["id"]]] if pl["copied"] else []
        if odd:
            g = group("Files that must be converted")
            for f in odd[:12]:
                g.add(Adw.ActionRow(title=esc(os.path.basename(f["path"])), title_lines=1,
                                    subtitle=esc(pl["why"][f["id"]]), subtitle_lines=0))
            if len(odd) > 12:
                g.add(Adw.ActionRow(title=f"and {len(odd) - 12} more"))
        notes = audio.check(p) + model.notes(p)
        if notes:
            g = group("Worth a look")
            for x in notes:
                r = Adw.ActionRow(title=esc(x), title_lines=0)
                r.add_prefix(Gtk.Image(icon_name="dialog-warning-symbolic"))
                g.add(r)
            u = model.used(p)
            if any(c["id"] not in u for c in p["chapters"]):
                g.set_header_suffix(button(None, None, lambda: self.edit(lambda: p.__setitem__(
                    "chapters", [c for c in p["chapters"] if c["id"] in u])), "Remove unused", ["flat"]))
        group("How the flow works", "Drag a file up or down to change the playing order. Drag its dot to a chapter; "
              "several files can lead to the same one. “Add next book” puts several books into one file; drag a book by its "
              "title to set which comes first. Drop a dot on empty space to disconnect it. "
              "Double-click a chapter to rename it, or a file to play it.")
