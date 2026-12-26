"""Counts MP3 and AAC frames, so chapter marks are exact."""

MP3_KBPS = {(1, 1): [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
            (2, 1): [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]}

MP3_RATE = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]}


class Counter:
    """Counts the samples in a stream of whole ADTS or MP3 frames."""

    def __init__(self, kind):
        self.kind, self.buf, self.samples, self.skip = kind, b"", 0, 0

    def frame(self, b, i):
        """(bytes, samples) of the frame at i, or None if there is no frame here."""
        if b[i] != 0xFF:
            return None
        if self.kind == "aac":
            n = (b[i + 3] & 3) << 11 | b[i + 4] << 3 | b[i + 5] >> 5
            return (n, 1024 * ((b[i + 6] & 3) + 1)) if b[i + 1] & 0xF6 == 0xF0 and n > 6 else None
        ver, layer = b[i + 1] >> 3 & 3, b[i + 1] >> 1 & 3
        br, sr = b[i + 2] >> 4, b[i + 2] >> 2 & 3
        if b[i + 1] < 0xE0 or ver == 1 or layer != 1 or not 0 < br < 15 or sr == 3:
            return None
        new = ver == 3
        kbps, pad = MP3_KBPS[(1 if new else 2, 1)][br], b[i + 2] >> 1 & 1
        return (144000 if new else 72000) * kbps // MP3_RATE[ver][sr] + pad, 1152 if new else 576

    def feed(self, data):
        b, i = self.buf + data, self.skip
        while i + 7 <= len(b):
            f = self.frame(b, i)
            if f:
                self.samples += f[1]
                i += f[0]
            else:
                i += 1
        if i >= len(b):
            self.buf, self.skip = b"", i - len(b)
        else:
            self.buf, self.skip = b[i:], 0
