package main

import "core:os"
import "core:strings"
import "core:time"
import win "core:sys/windows"

// FFmpeg and curl are console programs: started from an app without a console, each would open a black window.
// So the app joins the console of a helper that was started without a window, and they all share that one.
// (Hiding a console of our own would still flash up where Windows Terminal is the standard.)
system_start :: proc() {
	if win.GetConsoleWindow() == nil do join_console()
	here, err := os.get_executable_directory(context.temp_allocator)
	if err == nil do _ = os.set_env("PATH", strings.concatenate({here, "\\bin;", here, ";", os.get_env("PATH", context.temp_allocator)}, context.temp_allocator))
}

@(private = "file")
join_console :: proc() {
	folder: [win.MAX_PATH]u16
	n := win.GetSystemDirectoryW(raw_data(folder[:]), len(folder))
	if n == 0 || n >= len(folder) do return
	dir, _ := win.utf16_to_utf8(folder[:n], context.temp_allocator)
	line := win.utf8_to_wstring(strings.concatenate({"\"", dir, "\\cmd.exe\" /d /k"}, context.temp_allocator))
	start := win.STARTUPINFOW{cb = size_of(win.STARTUPINFOW)}
	helper: win.PROCESS_INFORMATION
	if !win.CreateProcessW(nil, line, nil, nil, false, win.CREATE_NO_WINDOW, nil, nil, &start, &helper) do return
	for _ in 0 ..< 100 { // its console needs a moment
		if win.AttachConsole(helper.dwProcessId) do break
		time.sleep(10 * time.Millisecond)
	}
	win.TerminateProcess(helper.hProcess, 0) // the console stays as long as someone uses it
	win.CloseHandle(helper.hThread)
	win.CloseHandle(helper.hProcess)
}
