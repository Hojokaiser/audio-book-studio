"""Audible's public catalogue."""
from .web import fetch, line, people, text

STORES = {"com": "United States", "co.uk": "United Kingdom", "ca": "Canada", "com.au": "Australia", "in": "India",
          "de": "Germany", "fr": "France", "it": "Italy", "es": "Spain", "com.br": "Brazil", "co.jp": "Japan"}

GROUPS = "contributors,media,product_attrs,product_desc,product_extended_attrs,series"


def audible(title, author, store):
    q = {"title": title, "author": author} if author else {"keywords": title}
    d = fetch(f"https://api.audible.{store}/1.0/catalog/products", num_results=15, response_groups=GROUPS,
              image_sizes="500,1024", products_sort_by="Relevance", **q)
    out = []
    for p in d.get("products") or []:
        if not p.get("title") or p.get("content_type") not in (None, "Product", "Performance", "Speech", "Lecture"):
            continue
        series, pics = (p.get("series") or [{}])[0], p.get("product_images") or {}
        name = line(p["title"])
        sub = line(p.get("subtitle"))
        out.append({"source": "Audible", "id": p["asin"], "store": store, "length": (p.get("runtime_length_min") or 0) * 60000,
                    "thumb": pics.get("500"), "cover": pics.get("1024") or pics.get("500"), "subtitle": sub,
                    "tags": {"title": name, "author": people(p.get("authors")),
                             "narrator": people(p.get("narrators")),
                             "series": line(series.get("title")), "part": series.get("sequence") or "",
                             "year": (p.get("release_date") or "")[:4], "publisher": line(p.get("publisher_name")),
                             "language": (p.get("language") or "").replace("_", " ").title(),
                             "description": text(p.get("publisher_summary") or p.get("merchandising_summary"))}})
    return out
