"""How the programs are called."""
from .programs import path


def fdkaac(kind, pl, out):
    """Command that reads raw 16-bit sound from its input."""
    adts = out.endswith(".aac")
    return [path("fdkaac"), "-S", "-R", "--raw-channels", str(pl["channels"]), "--raw-rate", str(pl["rate"]),
            "--raw-format", "S16L", "-p", {"fdk-lc": "2", "fdk-he": "5", "fdk-he2": "29"}[kind], "-b", str(pl["kbps"] * 1000)] + \
        (["-f", "2"] if adts else ["-G", "1"]) + ["-o", out, "-"]


def exhale(preset, wav, out):
    return [path("exhale"), preset, wav, out]
