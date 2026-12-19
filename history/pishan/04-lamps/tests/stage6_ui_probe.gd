extends SceneTree

var view: SubViewport
var session: Node2D
var map: Node2D
var output: String
var checks := 0
var failures := 0
var rows: Array = []

func _initialize() -> void:
	root.unfocusable = true
	root.hide()
	call_deferred("_run")

func _run() -> void:
	output = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	print("USER_DATA_DIR=", OS.get_user_data_dir())
	view = SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.size_2d_override = Vector2i(1280, 720)
	view.size_2d_override_stretch = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.gui_embed_subwindows = true
	root.add_child(view)
	session = preload("res://maps/painted_session.tscn").instantiate()
	session.save_path = "user://ui-probe-journey.json"
	view.add_child(session)
	map = session.map
	await _ticks(8)
	await _capture("01-title-1280.png")
	_check(_focused_text() == "新旅程", "title focuses first enabled entry")
	await _key(KEY_DOWN)
	_check(_focused_text() == "退出", "title Down reaches Quit")
	await _key(KEY_UP)
	await _key(KEY_ENTER)
	_check(session.journey_initialized and not session._title_open, "title Enter starts isolated new journey")
	await _ticks(5)
	await _capture("02-hud-1280.png")
	view.size = Vector2i(960,540)
	await _ticks(3)
	await _capture("03-hud-960.png")
	await _key(KEY_TAB)
	await _capture("04-journey-960.png")
	_check(session._menu_open and _focused_text() == "继续", "Tab opens journey and focuses Continue")
	await _key(KEY_DOWN)
	_check(_focused_text() == "保存并返回标题", "journey Down reaches save/title")
	await _key(KEY_DOWN)
	_check(_focused_text() == "操作设置", "journey Down reaches settings")
	await _key(KEY_ENTER)
	await _ticks(3)
	await _capture("05-settings-960.png")
	_check(map.controls.settings_open, "keyboard opens settings from journey")
	print("SETTINGS_FIRST_FOCUS ", _focused_text())
	await _key(KEY_TAB)
	print("SETTINGS_TAB_FOCUS ", _focused_text())
	_check(view.gui_get_focus_owner() == map.controls._joy_buttons.move_left, "Tab advances settings keyboard focus to gamepad cell")
	await _key(KEY_ESCAPE)
	_check(not map.controls.settings_open and not map.player.controls_frozen, "Escape closes settings and resumes")
	# Use legal long modifier bindings without changing the binding/capture implementation.
	map.controls._open_menu()
	for item in [["move_left",KEY_LEFT],["move_right",KEY_RIGHT],["jump",KEY_SPACE],["interact",KEY_ENTER],["sword",KEY_K],["shoot",KEY_J],["map",KEY_M],["move_down",KEY_DOWN]]:
		map.controls._key_buttons[item[0]].pressed.emit()
		await _key(item[1],true)
	await _capture("06-settings-long-960.png")
	map.controls._close_menu()
	map.has_bow = true
	map._refresh_prompts()
	await _ticks(4)
	await _capture("07-long-HUD-960.png")
	_check(map.shortcuts.get_global_rect().end.x <= 1256, "long valid shortcut text stays inside logical viewport")
	_check(map.shortcuts.get_global_rect().end.y < map.progress.get_global_rect().position.y, "shortcut text does not cover progress")
	view.size = Vector2i(1920,1080)
	await _ticks(3)
	await _capture("08-long-HUD-1920.png")
	view.size = Vector2i(1280,720)
	map.set_map_open(true)
	await _capture("09-overview-1280.png")
	map.set_map_open(false)
	await _key(KEY_TAB)
	await _capture("10-journey-1280.png")
	var f := FileAccess.open(output+"/geometry.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(rows,"\t"))
	f.close()
	print("UI_PROBE_RESULT checks=",checks," failures=",failures)
	quit(1 if failures else 0)

func _key(code: int, modified := false) -> void:
	for pressed in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		event.ctrl_pressed = modified
		event.alt_pressed = modified
		event.shift_pressed = modified
		Input.parse_input_event(event)
		view.push_input(event)
		await _ticks(2)

func _focused_text() -> String:
	var focus := view.gui_get_focus_owner()
	return str(focus.text) if focus is Button else str(focus)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _capture(name: String) -> void:
	await _ticks(3)
	RenderingServer.force_draw(false)
	var image := view.get_texture().get_image()
	if image.save_png(output+"/"+name) != OK:
		_check(false,"capture "+name)
	rows.append({"image":name,"physical_size":str(view.size),"logical_size":str(view.get_visible_rect()),"focus":_focused_text(),"journey_panel":str(session._panel.get_global_rect()),"settings_panel":str(map.controls._panel.get_global_rect()),"shortcut_rect":str(map.shortcuts.get_global_rect()),"shortcut_text":map.shortcuts.text,"progress_rect":str(map.progress.get_global_rect()),"hint_rect":str(map.hint.get_global_rect())})
	print("CAPTURE ",name)

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1
	print(("PASS:" if ok else "FAIL:"),message)
