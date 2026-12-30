package main

// The main window: where every part sits, the shortcuts, and the loop.

import "core/credit"
import "core/encoders"
import "core/model"
import "core/parts"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

BAR_H :: 52
TOOLS_H :: 48
SIDE_W :: 350

@(private = "file")
top_bar :: proc() {
	w := kit.ui.size.x
	kit.box({0, 0, w, BAR_H}, kit.PANEL)
	kit.box({0, BAR_H - 1, w, 1}, kit.EDGE)
	x: f32 = 10
	b := kit.button_width("Add books", .Plus)
	if kit.button({x, 9, b, 34}, "Add books", .Plus, tip = "Add a folder. Folders inside it become books of their own.") do add_books(true)
	x += b + 2
	if n, ok := kit.combo_button({x, 9, 26, 34}, {"Add a folder…", "Choose audio files…"}, "More ways to add"); ok do add_books(n == 0)
	x += 38
	tool :: proc(x: ^f32, i: kit.Icon, tip: string, on := true) -> bool {
		x^ += 36
		return kit.button({x^ - 36, 9, 34, 34}, "", i, .Flat, tip, on, tip)
	}
	if tool(&x, .Open, "Open a project (Ctrl+O)") do open_dialog()
	if tool(&x, .Save, "Save project (Ctrl+S)", len(app.p.files) > 0) do save()
	if tool(&x, .Undo, "Undo (Ctrl+Z)", len(app.undo) > 0) do do_undo()
	if tool(&x, .Redo, "Redo (Ctrl+Shift+Z)", len(app.redo) > 0) do do_redo()
	if len(app.p.files) > 0 {
		q := kit.Rect{max(x + 8, w / 2 - 162), 9, 324, 34}
		kit.box(q, kit.FIELD, 9)
		pages, icons := [?]Page{.Files, .Tags, .Flow}, [?]kit.Icon{.List, .Tag, .Flow}
		for s, i in ([]string{"Files", "Tags", "Flow"}) {
			page := pages[i]
			h := kit.Rect{q.x + 3 + f32(i) * 106, q.y + 3, 106, 28}
			if kit.button(h, s, icons[i], app.page == page ? .Normal : .Flat, name = s) do app.page = page
		}
	}
	busy := exporting()
	label := busy ? "Exporting…" : len(app.p.books) > 1 && app.p.out.apart ? "Export books" : "Export book"
	e := kit.button_width(label, .Export)
	if kit.button({w - e - 50, 9, 34, 34}, "", .Info, .Flat, "Components and updates", name = "Components and updates") do parts_view()
	if kit.button({w - e - 10, 9, e, 34}, label, .Export, .Main, busy ? "Show the progress" : "Write the finished audiobook (Ctrl+E)", len(app.p.files) > 0) {
		if busy do app.page = .Files
		else do export()
	}
}

@(private = "file")
empty_page :: proc(r: kit.Rect) {
	kit.box(r, kit.BG)
	y := r.y + r.h / 2 - 90
	kit.draw_icon(.Book, {r.x + r.w / 2 - 32, y - 50, 64, 64}, kit.ACCENT)
	kit.text("Make an audiobook", r.x, y + 46, kit.FG, 24, true, r.w, .Center)
	kit.text("Add a folder with one book or many, or drop files here.", r.x, y + 82, kit.DIM, 14, w = r.w, align = .Center)
	kit.text("Title, cover and chapter names can be looked up for you.", r.x, y + 104, kit.DIM, 14, w = r.w, align = .Center)
	a, b := kit.button_width("Add a folder", .Folder) + 10, kit.button_width("Choose audio files", .Plus) + 10
	x := r.x + (r.w - a - b - 10) / 2
	if kit.button({x, y + 134, a, 40}, "Add a folder", .Folder, .Main) do add_books(true)
	if kit.button({x + a + 10, y + 134, b, 40}, "Choose audio files", .Plus) do add_books(false)
	site_corner(r)
}

// The panel makes the page narrower. It waits until a click, a drag or a double click is over, so nothing moves under the mouse.
@(private = "file")
side_shown :: proc() -> bool {
	WAIT :: 380
	@(static) open: bool
	@(static) last: string
	@(static) at: u64
	want, now := app.sel != "" || app.overview, sdl.GetTicks()
	if last != app.sel {
		last, at = app.sel, now
	}
	if kit.ui.down do at = now
	if want == open do return open
	if app.overview || app.sel == "" && !kit.ui.down || want && !kit.ui.down && now - at > WAIT do open = want
	else do kit.ui.again = max(kit.ui.again, 2)
	return open
}

app_frame :: proc() {
	run_later()
	poll_dialog()
	poll_jobs()
	if leaving && !exporting() && !stop_work() {
		leaving = false
		quit()
	}
	s := kit.ui.size
	bottom: f32 = player.file != "" ? PLAYER_H : 0
	body := kit.Rect{0, BAR_H, s.x, s.y - BAR_H - bottom}
	layer := kit.ui.layer
	if on_toast() do kit.ui.layer = -1
	if len(app.p.files) == 0 && !export_shown() {
		if app.steps do end_steps(.Files)
		empty_page(body)
	} else {
		if app.page == .Find && !finding() do app.page = .Files
		if app.steps {
			steps_bar({0, body.y, body.w, STEPS_H})
			body.y += STEPS_H
			body.h -= STEPS_H
		}
		switch app.page {
		case .Tags: tags_view(body)
		case .Find: find_view(body)
		case .Files, .Flow:
			if app.page == .Files && export_shown() {
				kit.box(body, kit.BG)
				draw_export(body)
				break
			}
			if app.page == .Files && app.steps do files_foot(&body)
			side: f32 = side_shown() ? SIDE_W : 0
			tool_bar({0, body.y, body.w - side, TOOLS_H})
			page := kit.Rect{0, body.y + TOOLS_H, body.w - side, body.h - TOOLS_H}
			if app.page == .Files do list_view(page, true)
			else {
				if n := len(app.p.books); n != 1 { // one row above the flow: all books, or the only one
					q := kit.Rect{14, page.y + 8, page.w - 28, n > 1 ? 40 : 46}
					kit.box({page.x, page.y, page.w, q.h + 10}, kit.BG)
					if n > 1 do all_row(q)
					else do _ = book_row(q, "", false)
					page.y += q.h + 10
					page.h -= q.h + 10
				}
				if h := draw_tip(page); h > 0 {
					page.y += h
					page.h -= h
				}
				flow_view(page)
			}
			if side > 0 do side_panel({s.x - side, body.y, side, body.h})
		}
	}
	top_bar()
	if player.file != "" do draw_player({0, s.y - PLAYER_H, s.x, PLAYER_H})
	kit.ui.layer = layer
	draw_toasts(s.y - bottom)
	draw_modals()
	kit.ui.layer = kit.ui.top
	if !kit.ui.typing do app.typing = ""
	if len(app.modals) == 0 && kit.ui.combo.id == 0 {
		if kit.key(sdl.K_Z, true) do do_undo()
		if kit.key(sdl.K_Z, true, true) || kit.key(sdl.K_Y, true) do do_redo()
		if kit.key(sdl.K_S, true) && len(app.p.files) > 0 do save()
		if kit.key(sdl.K_O, true) do open_dialog()
		if kit.key(sdl.K_E, true) do export()
		if kit.key(sdl.K_ESCAPE) && !kit.ui.typing do select("")
		if len(app.p.files) > 0 && (app.page == .Files || app.page == .Flow) && !kit.ui.typing do flow_keys()
	}
}

@(private = "file")
leaving: bool // as soon as the export or other work has stopped

// The user wants to close the window.
quit :: proc() {
	if stop_work() {
		leaving = true
		return
	}
	if !make_way() do return
	if exporting() {
		@(static) b := []string{"Keep exporting", "Stop and quit"}
		ask({"Still exporting", "The books that are not finished will be missing.", b, 1, proc(i: int) {
			if i != 1 do return
			stop_export()
			leaving = true
		}})
		return
	}
	guard(proc() {app.quit = true})
}

// A changed copy: one page, and nothing works but closing it.
@(private = "file")
run_changed :: proc(script: bool) {
	fmt.eprintln("This copy was changed")
	for !app.quit {
		e: sdl.Event
		for got := sdl.WaitEventTimeout(&e, script ? 1 : 250); got; got = sdl.PollEvent(&e) {
			if e.type == .QUIT || e.type == .WINDOW_CLOSE_REQUESTED do app.quit = true
			else do kit.feed(&e)
		}
		if script do script_step()
		kit.begin()
		changed_page()
		kit.end()
		if script do script_after()
		kit.show()
		free_all(context.temp_allocator)
	}
	sdl.DestroyWindow(kit.ui.window)
	sdl.Quit()
}

// Everything from opening the window to closing it. Returns true if the program should start again.
run_app :: proc(args: []string, version: string) -> bool {
	context.allocator = heap()
	system_start()
	script := ""
	files := make([dynamic]string)
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--call":
			if !credit.genuine() {
				fmt.eprintln("This copy was changed")
				os.exit(1)
			}
			bridge()
			return false
		case "--script":
			i += 1
			if i < len(args) do script = args[i]
		case: append(&files, args[i])
		}
	}
	_ = sdl.SetAppMetadata(NAME, strings.clone_to_cstring(version), APP_ID)
	_ = sdl.SetHint(sdl.HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0") // so a quit is never the user's click, but the system's wish
	if !sdl.Init({.VIDEO, .AUDIO}) && !sdl.Init({.VIDEO}) || !kit.open(NAME, 1280, 800, script != "") {
		_ = sdl.ShowSimpleMessageBox({.ERROR}, NAME, sdl.GetError(), nil)
		os.exit(1)
	}
	if z, ok := strconv.parse_f64(os.get_env("ABS_ZOOM", context.temp_allocator)); ok do kit.ui.zoom = f32(z)
	if !script_load(script) do os.exit(2)
	if !credit.genuine() {
		run_changed(script != "")
		return false
	}
	use_project(model.empty(), new_memory())
	changed(false)
	if len(files) > 0 do load(files[:])
	if os.get_env("ABS_WENT_BACK", context.temp_allocator) != "" do message("An update was taken back", "The program did not start with the new parts, so it uses the ones it came with. Your projects are not affected.")
	else if script == "" && encoders.setting("updates", "yes") == "yes" do look_for_updates(true)
	if script == "" || os.get_env("ABS_MENU", context.temp_allocator) != "" do menu_start()
	begun := sdl.GetTicks()
	kit.ui.again = 2
	dropped := make([dynamic]string)
	for !app.quit {
		// sleep until something happens
		wait: i32 = -1
		if kit.ui.again > 0 || script != "" || dragging() || list_dragging() || find_dragging() do wait = 0
		else if playing() || kit.tip_waiting() do wait = 80
		else if len(app.toasts) > 0 do wait = 250
		if begun > 0 {
			if sdl.GetTicks() - begun > 3000 {
				parts.started() // it runs, so added parts are fine
				begun = 0
			} else if wait < 0 do wait = 250
		}
		if kit.ui.again > 0 do kit.ui.again -= 1
		e: sdl.Event
		got := wait == 0 ? sdl.PollEvent(&e) : wait < 0 ? sdl.WaitEvent(&e) : sdl.WaitEventTimeout(&e, wait)
		for got {
			#partial switch e.type {
			case .WINDOW_CLOSE_REQUESTED: quit()
			case .QUIT: app.quit = true // logging out, or ended from outside: no time for questions
			case .DROP_FILE: append(&dropped, strings.clone(string(e.drop.data)))
			case .DROP_COMPLETE:
				if len(dropped) > 0 && len(app.modals) == 0 {
					folder := false
					for d in dropped do if os.is_directory(d) do folder = true
					load(dropped[:], folder && len(app.p.files) > 0, folder ? "" : scope("")) // loose files join the chosen book
				}
				for d in dropped do delete(d)
				clear(&dropped)
			case: kit.feed(&e)
			}
			if e.type == .MOUSE_BUTTON_DOWN || e.type == .MOUSE_BUTTON_UP { // one press at a time, so none is lost
				kit.ui.again = max(kit.ui.again, 1)
				break
			}
			got = sdl.PollEvent(&e)
		}
		if script != "" do script_step()
		kit.begin()
		app_frame()
		kit.end()
		if script != "" do script_after()
		kit.show()
		free_all(context.temp_allocator)
	}
	_ = sdl.HideWindow(kit.ui.window) // gone at once, even if work has to be tidied up
	player_stop()
	stop_export()
	end_jobs()
	sdl.DestroyWindow(kit.ui.window)
	sdl.Quit()
	if app.again do _ = os.set_env("ABS_OPEN", app.path)
	return app.again
}
