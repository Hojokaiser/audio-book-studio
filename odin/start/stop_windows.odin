package start

import "core:os"
import win "core:sys/windows"

stop :: proc(why: string) -> ! {
	win.MessageBoxW(nil, win.utf8_to_wstring(why), win.utf8_to_wstring("Audio Book Studio could not start"), win.MB_ICONERROR)
	os.exit(1)
}
