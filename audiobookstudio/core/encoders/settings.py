"""Small settings that outlive a project."""
import json
import os

from ...host import DATA


def _file():
    return os.path.join(DATA, "settings.json")


def _load():
    try:
        with open(_file(), encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _save(d):
    os.makedirs(DATA, exist_ok=True)
    with open(_file() + ".tmp", "w", encoding="utf-8") as f:
        json.dump(d, f, indent=1)
    os.replace(_file() + ".tmp", _file())


def setting(name, value=None, store=False):
    """Read a small setting, or keep it with store=True."""
    d = _load()
    if store and d.get(name) != value:
        d[name] = value
        try:
            _save(d)
        except OSError:
            pass                                # only a convenience
    return d.get(name, value)
