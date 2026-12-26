"""Looks a book up online: title, author, reader, cover and chapters.

Audible's public catalogue has the chapters of each edition with their lengths, LibriVox those of its free
recordings, and Open Library the chapter names printed in the book, for editions that only say "Chapter 1".
Only the words typed into the search are sent. A project never holds anything but plain text and a picture.
"""
from .audible import GROUPS, STORES, audible  # noqa: F401
from .librivox import librivox  # noqa: F401
from .names import CREDITS, FRONT, NUMBER, PLAIN, WORDS, best, merge  # noqa: F401
from .openlibrary import contents, printed  # noqa: F401
from .searching import details, guess, same, search  # noqa: F401
from .web import CERTS, MOST, context, fetch, get, line, people, picture, text, why  # noqa: F401
