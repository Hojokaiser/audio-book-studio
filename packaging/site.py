#!/usr/bin/env python3
"""Changes the website in docs/:  site.py version 2026.12.26.15.30      after a release, for the download links
                                  site.py coffee https://...            shows the coffee section with this address; "" hides it"""
import pathlib, re, sys

page = pathlib.Path(__file__).resolve().parent.parent / "docs/index.html"
s = page.read_text()
what, value = sys.argv[1:]
if what == "version":
    assert re.fullmatch(r"[\d.]+", value)
    s = re.sub(r"20\d\d(\.\d\d){4}", value, s)
elif what == "coffee":
    assert value == "" or re.fullmatch(r'https://[^\s"<>]+', value), "an address with https:// please"
    hide = "" if value else " hidden"
    s = re.sub(r'(<a class="coffee-link" href="#coffee")( hidden)?>', rf"\1{hide}>", s)
    s = re.sub(r'(id="coffee")( hidden)?>', rf"\1{hide}>", s)
    s = re.sub(r'(id="coffee-button" href=")[^"]*', lambda m: m[1] + value, s)
    s = re.sub(r'(id="end" style="--above:)[^"]*', r"\g<1>" + ("var(--amber)" if value else "#101020"), s)
else:
    sys.exit(__doc__)
page.write_text(s)
