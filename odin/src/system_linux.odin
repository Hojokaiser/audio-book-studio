package main

import "core:c"
import "core:sys/posix"

foreign import libc "system:c"
@(default_calling_convention = "c")
foreign libc {
	mallopt :: proc(what, value: c.int) -> c.int ---
}

// A program that stops early must not take this one with it.
system_start :: proc() {
	posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
	// Large blocks go back to the system when they are freed. Without this it keeps them for later, more and more of them.
	mallopt(-3, 256 << 10) // M_MMAP_THRESHOLD
	mallopt(-1, 1 << 20) // M_TRIM_THRESHOLD
	mallopt(-8, 4) // M_ARENA_MAX
}
