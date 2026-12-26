package run

import "core:os"

@(private)
keep :: proc(f: ^os.File) {} // Linux hands on only what is asked for

@(private)
ERRORS :: os.File_Flags{.Read, .Write, .Create, .Trunc}
