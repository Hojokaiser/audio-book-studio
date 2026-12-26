"""The bar at the bottom that plays a file, to find where a chapter starts."""
import gi
gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk

try:
    gi.require_version("Gst", "1.0")
    from gi.repository import Gst
    Gst.init(None)
except (ValueError, ImportError):
    Gst = None

from ..core import model


class Player(Gtk.Revealer):
    def __init__(self, mark, error):
        super().__init__(transition_type=Gtk.RevealerTransitionType.SLIDE_UP)
        self.mark, self.error, self.file, self.pipe, self.timer, self.want = mark, error, None, None, 0, None
        box = Gtk.Box(spacing=8, margin_start=12, margin_end=12, margin_top=8, margin_bottom=8)

        def btn(icon, tip, fn, label=None):
            b = Gtk.Button(tooltip_text=tip, valign=Gtk.Align.CENTER)
            b.set_label(label) if label else b.set_icon_name(icon)
            b.connect("clicked", lambda *_: fn())
            box.append(b)
            return b
        self.toggle_b = btn("media-playback-pause-symbolic", "Play or pause", self.toggle)
        btn("media-seek-backward-symbolic", "Back 5 seconds", lambda: self.seek(self.now() - 5000))
        btn("media-seek-forward-symbolic", "Forward 15 seconds", lambda: self.seek(self.now() + 15000))
        self.name = Gtk.Label(ellipsize=3, max_width_chars=28, xalign=0)
        self.scale = Gtk.Scale(hexpand=True, adjustment=Gtk.Adjustment(upper=1, step_increment=1000, page_increment=15000))
        self.scale.update_property([Gtk.AccessibleProperty.LABEL], ["Position"])
        self.scale.connect("change-value", lambda _, t, v: self.seek(v) or False)
        self.time = Gtk.Label(css_classes=["numeric"])
        for w in (self.name, self.scale, self.time):
            box.append(w)
        btn(None, "Start a new chapter at this position", lambda: self.mark(self.file["id"], self.now()), "Start chapter here")
        btn("window-close-symbolic", "Close player", self.stop)
        self.set_child(box)

    def play(self, f, ms=0):
        if not Gst:
            return self.error("GStreamer is not installed, so files cannot be played here.")
        self.stop()
        self.pipe = Gst.ElementFactory.make("playbin", None)
        if not self.pipe:
            return self.error("The GStreamer base plugins are not installed.")
        self.file, self.want = f, ms
        self.pipe.set_property("uri", GLib.filename_to_uri(f["path"], None))
        self.pipe.set_property("flags", 0x12)            # sound and volume only, no cover picture
        bus = self.pipe.get_bus()
        bus.add_signal_watch()
        bus.connect("message", self.on_message)
        self.pipe.set_state(Gst.State.PLAYING)
        self.name.set_label(model.file_name(f["path"]))
        self.scale.set_range(0, f["duration"])
        self.toggle_b.set_icon_name("media-playback-pause-symbolic")
        self.set_reveal_child(True)
        self.timer = GLib.timeout_add(200, self.tick)

    def on_message(self, bus, m):
        if m.type == Gst.MessageType.ERROR:
            text = m.parse_error()[0].message
            self.stop()
            self.error(text)
        elif m.type == Gst.MessageType.EOS:
            self.pipe.set_state(Gst.State.PAUSED)
            self.toggle_b.set_icon_name("media-playback-start-symbolic")
        elif m.type == Gst.MessageType.ASYNC_DONE and self.want:
            ms, self.want = self.want, None
            self.seek(ms)

    def now(self):
        ok, t = self.pipe.query_position(Gst.Format.TIME) if self.pipe else (False, 0)
        return t // 1000000 if ok else 0

    def seek(self, ms):
        if self.pipe:
            ms = int(max(0, min(ms, self.file["duration"] - 200)))
            self.pipe.seek_simple(Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, ms * 1000000)

    def toggle(self):
        if self.pipe:
            playing = self.pipe.get_state(0)[1] == Gst.State.PLAYING
            self.pipe.set_state(Gst.State.PAUSED if playing else Gst.State.PLAYING)
            self.toggle_b.set_icon_name(f"media-playback-{'start' if playing else 'pause'}-symbolic")

    def tick(self):
        if not self.want:
            t = self.now()
            self.scale.set_value(t)
            self.time.set_label(f"{model.clock(t, True)} / {model.clock(self.file['duration'])}")
        return True

    def stop(self):
        if self.timer:
            GLib.source_remove(self.timer)
            self.timer = 0
        if self.pipe:
            self.pipe.get_bus().remove_signal_watch()
            self.pipe.set_state(Gst.State.NULL)
            self.pipe = None
        self.set_reveal_child(False)
