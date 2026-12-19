extends SceneTree
var checks := 0
var failures := 0
var session: Node2D
var output: String
var measurements: Array = []

func _initialize() -> void:
	root.unfocusable = true
	root.hide()
	call_deferred("_run")

func _run() -> void:
	output = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	print("USER_DATA_DIR=",OS.get_user_data_dir())
	session = preload("res://maps/painted_session.tscn").instantiate()
	session.save_path = "user://ui-matrix-journey.json"
	root.add_child(session)
	await _ticks(6)
	for physical in [Vector2i(960,540),Vector2i(1280,720),Vector2i(1024,768),Vector2i(1600,900),Vector2i(1920,1080),Vector2i(1920,800)]:
		root.size = physical
		await _ticks(5)
		var logical := root.get_visible_rect()
		print("WINDOW ",physical," logical=",logical," transform=",root.get_final_transform()," content_scale_size=",root.content_scale_size," mode=",root.content_scale_mode," aspect=",root.content_scale_aspect)
		_check(logical.encloses(session._panel.get_global_rect()),"title contained at native window "+str(physical))
		_check(logical.encloses(session.map.controls._panel.get_global_rect()),"settings contained at native window "+str(physical))
		measurements.append({"physical":str(physical),"logical":str(logical),"transform":str(root.get_final_transform()),"title":str(session._panel.get_global_rect()),"settings":str(session.map.controls._panel.get_global_rect())})
	root.size = Vector2i(1280,720)
	session._start_new()
	await _ticks(5)
	await _key(KEY_ESCAPE)
	var controls: Node = session.map.controls
	_check(controls.settings_open,"Escape opens settings from gameplay")
	var expected: Array = []
	for action in controls.ACTIONS:
		expected.append(controls._key_buttons[action])
		expected.append(controls._joy_buttons[action])
	var visited: Array = [root.gui_get_focus_owner()]
	for i in 17:
		await _key(KEY_TAB)
		visited.append(root.gui_get_focus_owner())
	_check(visited == expected,"Tab visits every keyboard and gamepad binding in row order")
	await _key(KEY_TAB)
	_check(root.gui_get_focus_owner().text == "恢复默认","Tab reaches Reset")
	await _key(KEY_TAB)
	_check(root.gui_get_focus_owner().text == "完成（Esc / 手柄 Start）","Tab reaches Done")
	await _key(KEY_ENTER)
	_check(not controls.settings_open and not session.map.player.controls_frozen,"keyboard Done resumes gameplay")
	await _key(KEY_ESCAPE)
	await _key(KEY_ENTER)
	_check(controls._capturing_action == "move_left","Enter on first binding starts capture")
	await _key(KEY_TAB)
	_check(controls._capturing_action == "move_left" and controls._status.text.contains("Tab"),"reserved Tab still rejected during capture")
	await _key(KEY_ESCAPE)
	_check(controls.settings_open and controls._capturing_action.is_empty(),"Escape cancels capture while keeping settings open")
	await _key(KEY_ESCAPE)
	await _key(KEY_TAB)
	_check(session._menu_open,"Tab still opens journey")
	await _key(KEY_TAB)
	_check(not session._menu_open,"Tab still closes journey")
	var file := FileAccess.open(output+"/window-measurements.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(measurements,"\t"))
	file.close()
	print("MATRIX_RESULT checks=",checks," failures=",failures)
	quit(1 if failures else 0)

func _key(code: int) -> void:
	for pressed in [true,false]:
		var event := InputEventKey.new()
		event.keycode=code
		event.physical_keycode=code
		event.pressed=pressed
		Input.parse_input_event(event)
		await _ticks(2)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1
	print(("PASS:" if ok else "FAIL:"),message)
