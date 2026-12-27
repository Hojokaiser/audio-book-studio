"""Tags as FFmpeg shows them, under our own names."""

# our name: the names other programs use, best first
READ = {"title": ["title"], "album": ["album"], "author": ["album_artist", "artist", "author"],
        "narrator": ["narrator", "nrt", "©nrt", "composer"], "series": ["series", "mvnm"],
        "part": ["series-part", "part", "mvin"], "year": ["date", "year", "tyer"], "genre": ["genre"],
        "publisher": ["publisher", "tpub", "organization"], "language": ["language", "tlan"],
        "description": ["description", "synopsis", "comment"], "track": ["track"], "disc": ["disc"]}


def read(raw):
    low = {k.lower(): str(v).strip() for k, v in raw.items()}
    for k in list(low):   # FFmpeg 9.1 shows the language of a comment: comment-eng
        if len(k) > 4 and k[-4] == "-" and not low.get(k[:-4]):
            low[k[:-4]] = low[k]
    out = {}
    for k, names in READ.items():
        v = next((low[n] for n in names if low.get(n)), "")
        if v and not (k == "language" and v == "und"):
            out[k] = v
    return out
