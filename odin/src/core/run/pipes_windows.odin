package run

import "core:os"
import win "core:sys/windows"

// Windows hands every pipe to every program that is started. If the encoder also held our end of its own input,
// it would never see the end of the sound and wait for ever.
@(private)
keep :: proc(f: ^os.File) {
	if f != nil do win.SetHandleInformation(win.HANDLE(os.fd(f)), win.HANDLE_FLAG_INHERIT, 0)
}

@(private)
ERRORS :: os.File_Flags{.Read, .Write, .Create, .Trunc, .Inheritable} // or its messages are lost
