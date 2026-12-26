package audio

import win "core:sys/windows"

// Free bytes on the disk of this folder.
free_space :: proc(folder: string) -> (n: int, ok: bool) {
	free: win.ULARGE_INTEGER
	if !win.GetDiskFreeSpaceExW(win.utf8_to_wstring(folder), &free, nil, nil) do return 0, false
	return int(free), true
}
