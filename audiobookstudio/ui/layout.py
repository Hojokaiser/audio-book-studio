"""Where everything sits in the window, and the shortcuts."""
from gi.repository import Adw, Gdk, Gio, Gtk

from .flow import Flow, KIND
from .player import Player
from .widgets import button


class Layout:
    def build_ui(self):
        bar = Adw.HeaderBar()
        self.stack = Adw.ViewStack()
        bar.set_title_widget(Adw.ViewSwitcher(stack=self.stack, policy=Adw.ViewSwitcherPolicy.WIDE))
        add = Adw.SplitButton(tooltip_text="Add audio files", menu_model=Gio.Menu())
        add.set_child(Adw.ButtonContent(icon_name="list-add-symbolic", label="Add files"))
        add.connect("clicked", lambda *_: self.add())
        add.get_menu_model().append("Add a folder…", "win.folder")
        add.get_menu_model().append("Add files as the next book…", "win.book")
        add.get_menu_model().append("Add a folder as the next book…", "win.bookfolder")
        for name, fn in (("folder", self.add_folder), ("book", lambda: self.add(True)),
                         ("bookfolder", lambda: self.add_folder(True))):
            a = Gio.SimpleAction(name=name)
            a.connect("activate", lambda *_, fn=fn: fn())
            self.add_action(a)
        bar.pack_start(add)
        bar.pack_start(button("document-open-symbolic", "Open a project (Ctrl+O)", self.open))
        bar.pack_start(button("document-save-symbolic", "Save project (Ctrl+S)", self.save))
        self.undo_b = button("edit-undo-symbolic", "Undo (Ctrl+Z)", self.do_undo)
        self.redo_b = button("edit-redo-symbolic", "Redo (Ctrl+Shift+Z)", self.do_redo)
        bar.pack_start(self.undo_b)
        bar.pack_start(self.redo_b)
        self.export_b = button("audio-x-generic-symbolic", "Write the finished audiobook (Ctrl+E)", self.export,
                               "Export book", ["suggested-action"])
        bar.pack_end(self.export_b)

        self.flow = Flow()
        self.flow.connect("selected", lambda _, i: self.select(i))
        self.flow.connect("opened", self.on_opened)
        self.flow.connect("linked", self.on_linked)
        self.flow.connect("moved", self.on_moved)
        fbar = Gtk.Box(spacing=6, margin_start=12, margin_end=12, margin_top=8, margin_bottom=8)
        fbar.append(button("list-add-symbolic", "Put another book into the same file, after this one", lambda: self.add(True), "Add next book"))
        fbar.append(button("system-search-symbolic", "Look the book up, or choose how many chapters it has", self.ask_chapters, "Set up chapters"))
        fbar.append(button("document-edit-symbolic", "Change all chapter names at once", self.names, "Names"))
        fbar.append(button("view-sort-ascending-symbolic", "Sort files by name", self.sort, "Sort"))
        fbar.append(button("emblem-system-symbolic", "Format and sound quality", lambda: self.select(""), "Output"))
        fbar.append(Gtk.Box(hexpand=True))
        for k, t in (("chapter", "starts a chapter"), ("bad", "no chapter mark")):
            fbar.append(Gtk.Label(use_markup=True, label=f'<span foreground="{KIND[k]}">●</span> {t}', css_classes=["caption"]))
        fbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        fbox.append(fbar)
        self.scroll = Gtk.ScrolledWindow(child=self.flow, vexpand=True)
        self.scroll.get_vadjustment().connect("value-changed", lambda *_: self.flow.queue_draw())
        fbox.append(self.scroll)
        self.stack.add_titled_with_icon(fbox, "flow", "Flow", "network-workgroup-symbolic")
        self.tag_page = Adw.Bin()
        self.stack.add_titled_with_icon(self.tag_page, "tags", "Tags", "user-bookmarks-symbolic")

        self.side = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER, width_request=340)
        self.split = Adw.OverlaySplitView(content=self.stack, sidebar=self.side, sidebar_position=Gtk.PackType.END,
                                          min_sidebar_width=340, max_sidebar_width=380)
        self.stack.connect("notify::visible-child-name",
                           lambda *_: self.split.set_show_sidebar(self.stack.get_visible_child_name() == "flow"))
        empty = Adw.StatusPage(icon_name="audio-x-generic-symbolic", title="Make an audiobook",
                               description="Add audio files or a folder, or drop them here. Each file becomes a chapter, "
                               "and you can change everything.")
        empty.set_child(button("list-add-symbolic", "Add audio files", self.add, "Add files", ["pill", "suggested-action"]))
        empty.get_child().set_halign(Gtk.Align.CENTER)
        self.pages = Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE)
        self.pages.add_named(empty, "empty")
        self.pages.add_named(self.split, "main")
        view = Adw.ToolbarView(content=self.pages)
        view.add_top_bar(bar)
        self.player = Player(self.split_at, lambda t: self.message("Could not play this file", t))
        view.add_bottom_bar(self.player)
        self.toasts = Adw.ToastOverlay(child=view)
        self.set_content(self.toasts)

        drop = Gtk.DropTarget.new(Gdk.FileList, Gdk.DragAction.COPY)
        drop.connect("drop", lambda _, v, x, y: self.load([f.get_path() for f in v.get_files() if f.get_path()]) or True)
        self.add_controller(drop)
        keys = Gtk.ShortcutController(scope=Gtk.ShortcutScope.GLOBAL)
        for k, fn in (("<Control>z", self.do_undo), ("<Control><Shift>z", self.do_redo), ("<Control>s", self.save),
                      ("<Control>o", self.open), ("<Control>e", self.export)):
            keys.add_shortcut(Gtk.Shortcut.new(Gtk.ShortcutTrigger.parse_string(k),
                                               Gtk.CallbackAction.new(lambda *_, fn=fn: fn() or True)))
        self.add_controller(keys)
        c = Gtk.EventControllerKey()
        c.connect("key-pressed", self.on_key)
        self.flow.add_controller(c)
        self.connect("close-request", self.on_close)
