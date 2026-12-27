"""Who made this app. The words and addresses come only from credit/credit.txt, sealed (RSA-4096 with SHA-512) by its maker."""
import hashlib
import json
import pathlib
import re

HERE = pathlib.Path(__file__).resolve().parents[2] / "credit"
SHA512 = bytes.fromhex("3051300d060960864801650304020305000440")


def read(folder=HERE):
    """What the file says, or None if it is missing or was changed."""
    try:
        seal, body = (folder / "credit.txt").read_bytes().split(b"\n", 1)
        n = int((folder / "credit.key").read_text().strip(), 16)
        m = re.fullmatch(rb"// ([0-9a-f]{1024})", seal)
        want = b"\0\1" + b"\xff" * (512 - 3 - 19 - 64) + b"\0" + SHA512 + hashlib.sha512(body).digest()
        if m and n.bit_length() == 4096 and pow(int(m[1], 16), 65537, n).to_bytes(512, "big") == want:
            return json.loads(body)
    except (OSError, ValueError):
        pass
    return None
