package main

// The entry in the computer's app menu, with the icon. Installed packages bring their own; an AppImage is only a file,
// so without this the desktop knows neither its name nor its icon. It is made only when the user says so.

import "core/encoders"
import "core:os"
import "core:strings"

@(private = "file")
data_folder :: proc() -> string {
	if d := os.get_env("XDG_DATA_HOME", context.temp_allocator); strings.has_prefix(d, "/") do return d
	return strings.concatenate({os.get_env("HOME", context.temp_allocator), "/.local/share"}, context.temp_allocator)
}
@(private = "file")
entry_file :: proc() -> string {return strings.concatenate({data_folder(), "/applications/", APP_ID, ".desktop"}, context.temp_allocator)}
@(private = "file")
icon_file :: proc() -> string {return strings.concatenate({data_folder(), "/icons/hicolor/scalable/apps/", APP_ID, ".svg"}, context.temp_allocator)}

// Only an AppImage needs it.
menu_possible :: proc() -> bool {
	return ODIN_OS == .Linux && os.get_env("APPIMAGE", context.temp_allocator) != "" && os.get_env("APPDIR", context.temp_allocator) != ""
}

menu_has :: proc() -> bool {return os.exists(entry_file())}

// A path as the Exec line wants it.
@(private = "file")
quoted :: proc(path: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_byte(&b, '"')
	for c in transmute([]u8)path {
		switch c {
		case '"', '`', '$': strings.write_string(&b, `\\`) // once for the value, once for the quotes
		case '\\': strings.write_string(&b, `\\\`)
		case '%': strings.write_byte(&b, '%')
		}
		strings.write_byte(&b, c)
	}
	strings.write_byte(&b, '"')
	return strings.to_string(b)
}

menu_add :: proc() -> bool {
	app := os.get_env("APPIMAGE", context.temp_allocator)
	picture, err := os.read_entire_file(strings.concatenate({os.get_env("APPDIR", context.temp_allocator), "/", APP_ID, ".svg"}, context.temp_allocator), context.temp_allocator)
	if err != nil do return false
	text := strings.concatenate({"[Desktop Entry]\nType=Application\nName=", NAME, "\nComment=Join audio files into one book with chapters\nExec=", quoted(app),
		" %F\nIcon=", icon_file(), "\nTerminal=false\nCategories=AudioVideo;Audio;\nStartupWMClass=", APP_ID, "\n"}, context.temp_allocator)
	if old, e := os.read_entire_file(entry_file(), context.temp_allocator); e == nil && string(old) == text && os.exists(icon_file()) do return true
	for f in ([]string{icon_file(), entry_file()}) do _ = os.make_directory_all(f[:strings.last_index_byte(f, '/')])
	return os.write_entire_file(icon_file(), picture) == nil && os.write_entire_file(entry_file(), text) == nil // the picture first, so the entry never lacks it
}

menu_remove :: proc() {
	_ = os.remove(entry_file())
	_ = os.remove(icon_file())
}

// At the start: an entry made earlier follows the program to its newest file. Otherwise it is offered once.
menu_start :: proc() {
	if !menu_possible() do return
	if menu_has() {
		_ = menu_add()
	} else if encoders.setting("menu", "") == "" {
		encoders.keep_setting("menu", "asked")
		toast("Add Audio Book Studio and its icon to your app menu?", "Add", proc() {
			toast(menu_add() ? "Added to your app menu" : "The app menu could not be changed")
		})
	}
}
