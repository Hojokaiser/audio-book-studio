"""The Tags page."""
import os

from gi.repository import Adw, Gtk

from ..core import model
from .widgets import button, esc

IMAGE = ["png", "jpg", "jpeg"]


class TagsView:
    def tag_view(self):
        page, p = Adw.PreferencesPage(), self.p
        g = Adw.PreferencesGroup(title="Cover")
        row = Gtk.Box(spacing=18)
        pic = Gtk.Picture(width_request=180, height_request=180, content_fit=Gtk.ContentFit.CONTAIN, css_classes=["card"],
                          alternative_text="Cover picture")
        if p["cover"] and os.path.exists(p["cover"]):
            pic.set_filename(p["cover"])
        row.append(pic)
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, valign=Gtk.Align.CENTER)
        col.append(button(None, None, lambda: self.pick("Choose a cover", "Pictures", IMAGE, lambda f: self.edit(
            lambda: p.__setitem__("cover", f))), "Choose picture…"))
        if p["files"]:
            col.append(button(None, "Find the cover and the tags online", self.look_up, "Look up book…"))
        if p["cover"]:
            col.append(button(None, None, lambda: self.edit(lambda: p.__setitem__("cover", None)), "Remove", ["flat"]))
        row.append(col)
        g.add(row)
        page.add(g)
        g = Adw.PreferencesGroup(title="Book", description="Written into the finished book: ID3 for MP3, and the matching "
                                 "tags for M4B, Opus and Matroska. Your original files keep theirs.")
        for k, title in model.FIELDS[:-1]:
            self.entry(g, title, p["tags"], k)
        page.add(g)
        g = Adw.PreferencesGroup(title="Description")
        tv = Gtk.TextView(wrap_mode=Gtk.WrapMode.WORD_CHAR, top_margin=10, bottom_margin=10, left_margin=12, right_margin=12,
                          height_request=110, css_classes=["card"], accepts_tab=False)
        buf, state = tv.get_buffer(), {"pushed": False}
        buf.set_text(p["tags"].get("description", ""))

        def typed(*_):
            if not state["pushed"]:
                self.push()
                state["pushed"] = True
            p["tags"]["description"] = buf.get_text(*buf.get_bounds(), False)
            self.changed(False)
        buf.connect("changed", typed)
        g.add(tv)
        page.add(g)
        g = Adw.PreferencesGroup(title="Other tags", description="For anything else, such as ASIN or ISBN.")
        g.set_header_suffix(button("list-add-symbolic", "Add a tag", lambda: self.edit(
            lambda: p["more"].append({"name": "", "value": ""})), css=["flat"]))
        for m in p["more"]:
            r = Adw.ExpanderRow(title=esc(m["name"] or "New tag"), subtitle=esc(m["value"]), expanded=not m["name"])

            class Rows:         # lets entry() add to an expander as if it were a group
                add = r.add_row
            hook = lambda r=r, m=m: (r.set_title(esc(m["name"] or "New tag")), r.set_subtitle(esc(m["value"])))
            self.entry(Rows, "Name", m, "name", hook)
            self.entry(Rows, "Value", m, "value", hook)
            r.add_suffix(button("user-trash-symbolic", "Remove this tag", lambda m=m: self.edit(lambda: p["more"].remove(m)), css=["flat"]))
            g.add(r)
        page.add(g)
        return page
