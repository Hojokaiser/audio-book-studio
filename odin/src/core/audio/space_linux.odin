package audio

import "core:strings"
import "core:sys/posix"

// Free bytes on the disk of this folder.
free_space :: proc(folder: string) -> (n: int, ok: bool) {
	s: posix.statvfs_t
	if posix.statvfs(strings.clone_to_cstring(folder, context.temp_allocator), &s) != .OK do return 0, false
	return int(s.f_bavail) * int(s.f_frsize), true
}
