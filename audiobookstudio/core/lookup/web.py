"""Secure connections and cleaning up what comes back."""
import html
import json
import os
import re
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request

MOST = 20_000_000               # bytes in one answer

CERTS = ["/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt", "/etc/ssl/ca-bundle.pem", "/etc/ssl/cert.pem",
         os.path.join(sys.prefix, "etc", "ssl", "cert.pem")]          # the last one comes with the Windows version


def context():
    c = ssl.create_default_context()
    here = os.environ.get("SSL_CERT_FILE")
    for f in [here] if here else CERTS:         # a bundled Python may look in the wrong place for them
        if os.path.exists(f):
            try:
                c.load_verify_locations(f)
                break
            except (OSError, ssl.SSLError):
                pass
    return c


def get(url, **query):
    if query:
        url += "?" + urllib.parse.urlencode(query)
    r = urllib.request.Request(url, headers={"User-Agent": "AudioBookStudio"})
    with urllib.request.urlopen(r, timeout=20, context=context()) as a:
        d = a.read(MOST + 1)
    if len(d) > MOST:
        raise ValueError("answer too long")
    return d


def fetch(url, **query):
    return json.loads(get(url, **query))


def text(s):
    s = re.sub(r"(?i)</p>", "\n\n", re.sub(r"(?i)<br\s*/?>", "\n", s or ""))
    s = html.unescape(re.sub(r"<[^>]+>", "", s)).replace("\r", "")
    return re.sub(r"\n\s*\n\s*", "\n\n", re.sub(r"[ \t]+", " ", s)).strip()


def line(s):
    return re.sub(r"\s+", " ", text(s))


def people(names):
    """Without the translators and others that Audible lists as "Name - translator"."""
    names = [line(a.get("name")) for a in names or []]
    return ", ".join([n for n in names if not re.search(r" [-–—] ", n)] or names)


def why(e):
    if isinstance(e, urllib.error.HTTPError):
        return f"answered with error {e.code}"
    if isinstance(e, (urllib.error.URLError, OSError)):
        return "no connection"
    return "gave an answer this app does not understand"


def picture(url):
    """A cover as (bytes, extension), or None."""
    if not (url or "").startswith("https://"):
        return None
    d = get(url)
    ext = ".jpg" if d[:3] == b"\xff\xd8\xff" else ".png" if d[:8] == b"\x89PNG\r\n\x1a\n" else None
    return (d, ext) if ext else None
