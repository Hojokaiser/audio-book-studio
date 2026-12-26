package audio

// Counts MP3 and AAC frames, so chapter marks are exact.

@(private, rodata)
MP3_KBPS := [2][15]int{
	{0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320},
	{0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160},
}
@(private, rodata)
MP3_RATE := [4][3]int{{11025, 12000, 8000}, {}, {22050, 24000, 16000}, {44100, 48000, 32000}}

Counter :: struct {
	aac:     bool,
	rest:    [dynamic]u8, // the start of a frame whose end has not come yet
	skip:    int,
	samples: int,
}

@(private)
frame :: proc(aac: bool, b: []u8) -> (bytes, samples: int) { // 0 if there is no frame here
	if b[0] != 0xFF do return
	if aac {
		n := int(b[3] & 3) << 11 | int(b[4]) << 3 | int(b[5]) >> 5
		if b[1] & 0xF6 == 0xF0 && n > 6 do return n, 1024 * (int(b[6] & 3) + 1)
		return
	}
	ver, layer, br, sr := b[1] >> 3 & 3, b[1] >> 1 & 3, b[2] >> 4, b[2] >> 2 & 3
	if b[1] < 0xE0 || ver == 1 || layer != 1 || br == 0 || br == 15 || sr == 3 do return
	new := ver == 3
	return (new ? 144000 : 72000) * MP3_KBPS[new ? 0 : 1][br] / MP3_RATE[ver][sr] + int(b[2] >> 1 & 1), new ? 1152 : 576
}

count :: proc(c: ^Counter, data: []u8) {
	append(&c.rest, ..data)
	b, i := c.rest[:], c.skip
	for i + 7 <= len(b) {
		n, s := frame(c.aac, b[i:])
		c.samples += s
		i += n > 0 ? n : 1
	}
	if i >= len(b) {
		c.skip = i - len(b)
		clear(&c.rest)
	} else {
		c.skip = 0
		left := len(b) - i
		copy(b, b[i:])
		resize(&c.rest, left)
	}
}
