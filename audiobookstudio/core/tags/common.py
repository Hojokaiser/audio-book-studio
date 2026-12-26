"""What all formats share."""

VORBIS = {"title": ["TITLE", "ALBUM"], "author": ["ARTIST", "ALBUMARTIST"], "narrator": ["COMPOSER", "NARRATOR"],
          "series": ["SERIES"], "part": ["SERIES-PART"], "year": ["DATE"], "genre": ["GENRE"],
          "publisher": ["PUBLISHER"], "language": ["LANGUAGE"], "description": ["DESCRIPTION"]}


def mime(path):
    with open(path, "rb") as f:
        return "image/png" if f.read(4) == b"\x89PNG" else "image/jpeg"


def extra(p):
    return [(m["name"].strip(), m["value"]) for m in p["more"] if m["name"].strip() and m["value"].strip()]


def pairs(p):
    """Name and value pairs for Vorbis comments and Matroska."""
    out = [(n, p["tags"][k]) for k, names in VORBIS.items() if p["tags"].get(k) for n in names]
    return out + extra(p)


def picture(p):
    with open(p["cover"], "rb") as f:
        return f.read()
