"""Tells real chapter names from plain numbers and credits."""
import re

WORDS = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen " \
        "eighteen nineteen twenty".split()

NUMBER = r"(?:\d+|[ivxlc]+|" + "|".join(WORDS) + ")"

PLAIN = re.compile(rf"^\W*(?:(?:chapter|kapitel|chapitre|cap[ií]tulo|capitolo|track|part)\W*)?{NUMBER}\W*$", re.I)

CREDITS = re.compile(r"^\W*(opening|end|closing) credits\W*$|^\W*(intro|outro|credits)\W*$", re.I)

FRONT = re.compile(r"^\W*(list of|note on|notes?\b|introduction|foreword|preface|contents|maps?\b|illustrations|dedication|"
                   r"acknowledge?ments?|about the|copyright|index|bibliography|appendi|title page|cover)", re.I)


def merge(marks, names):
    """Give plain "Chapter 1" marks their printed names, or None if the numbers do not agree."""
    plain = [m for m in marks if PLAIN.match(m["name"])]
    if len(plain) != len(names) or len(plain) < len(marks) / 2:
        return None
    todo = iter(names)
    return [{**m, "name": f"{m['name'].strip(' .:')}: {next(todo)}"} if PLAIN.match(m["name"]) else m for m in marks]


def best(lists, count):
    """Which list to show first for a book with this many chapters: real names, as long as they fit."""
    def rank(i):
        _, marks, timed = lists[i]
        plain = sum(bool(PLAIN.match(m["name"])) for m in marks) > len(marks) / 2
        fits = timed or len(marks) == count
        return not fits, plain, i
    return min(range(len(lists)), key=rank) if lists else None
