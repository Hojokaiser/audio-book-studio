"""The main window, put together from its parts. Each part is a file of its own.

A part may call the others only through self, so it can be changed or replaced alone.
"""
from gi.repository import Adw

from ..core import model
from .chapter_setup import ChapterSetup
from .encoder_setup import EncoderSetup
from .export_view import ExportView
from .files_view import FilesView
from .flow_view import FlowView
from .layout import Layout
from .lookup_view import LookupView
from .names_view import NamesView
from .output_panel import OutputPanel
from .panels import Panels
from .pauses_view import PausesView
from .shell import Shell
from .tags_view import TagsView
from .widgets import NAME


class Window(Shell, Layout, FlowView, Panels, OutputPanel, EncoderSetup, TagsView,
             ChapterSetup, LookupView, NamesView, PausesView, FilesView, ExportView, Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title=NAME, default_width=1280, default_height=800)
        self.p, self.path = model.empty(), None
        self.undo, self.redo, self.dirty, self.closing, self.sel = [], [], False, False, ""
        self.build_ui()
        self.changed(fresh=True)
