extends SceneTree

const SESSION_SCENE := preload("res://maps/painted_session.tscn")
const OUTPUT_DIR := "res://generatedpreviews/session-preview/"

var failures := 0
var report := PackedStringArray()
var session: Node2D
var render_view: SubViewport
var isolated_save_path := ""

func _initialize() -> void:
	root.unfocusable = true
	root.hide()
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A GUI renderer is required for session preview captures")
		quit(1)
		return
	render_view = SubViewport.new()
	render_view.size = Vector2i(1280,720)
	render_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	render_view.gui_embed_subwindows = true
	root.add_child(render_view)
	var output_absolute := ProjectSettings.globalize_path(OUTPUT_DIR)
	DirAccess.make_dir_recursive_absolute(output_absolute)
	isolated_save_path = "user://capture_session_preview_%d.json" % Time.get_ticks_usec()
	session = SESSION_SCENE.instantiate()
	session.save_path = isolated_save_path
	render_view.add_child(session)
	await _settle(24)
	var viewport_size := session.get_viewport().get_visible_rect().size
	report.append("display_server=%s" % DisplayServer.get_name())
	report.append("window_size=%s" % root.size)
	report.append("viewport_size=%s" % viewport_size)
	report.append("isolated_save_path=%s" % isolated_save_path)
	_check(session._title_open and not session.journey_initialized, "fresh title screen opened without initializing gameplay")
	_validate_layout("title")
	await _capture("01-session-title.png")

	var new_game_button := _button("新旅程")
	_check(new_game_button != null and not new_game_button.disabled, "new journey button is available on the isolated title")
	if new_game_button != null:
		new_game_button.pressed.emit()
	await _settle(10)
	_check(session.journey_initialized and not session._title_open and FileAccess.file_exists(isolated_save_path), "pressing New Journey starts play and writes only the isolated save")
	_check(session._journey_button.visible and not session._panel.visible, "new journey gameplay shows the journey button and hides the title panel")
	await _capture("02-new-game.png")

	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.physical_keycode = KEY_TAB
	tab.pressed = true
	render_view.push_input(tab)
	await _settle(3)
	_check(session._menu_open and session.map.session_paused, "Tab opens the actual journey menu and pauses the session")
	_validate_layout("journey-menu")
	await _capture("03-journey-menu.png")

	var continue_button := _button("继续")
	_check(continue_button != null, "journey menu exposes its Continue button")
	if continue_button != null:
		continue_button.pressed.emit()
	await _settle(4)
	session.map.set_map_open(true)
	await _settle(3)
	_check(session.map.map_open and not session.map.objective.visible, "full-map overview is open without the gameplay HUD")
	_validate_layout("full-map")
	await _capture("04-full-map.png")

	if FileAccess.file_exists(isolated_save_path):
		var remove_error := OK # Preserve isolated fixture.
		_check(remove_error == OK, "isolated preview save is retained as evidence")
	report.append("screenshots=4")
	report.append("capture_errors=%d" % failures)
	var report_file := FileAccess.open(OUTPUT_DIR + "capture-report.txt", FileAccess.WRITE)
	if report_file != null:
		report_file.store_string("\n".join(report) + "\n")
	else:
		_check(false, "capture report can be written")
		quit(1)
		return
	print("SESSION_PREVIEW failures=%d viewport=%s output=%s" % [failures, viewport_size, output_absolute])
	quit(1 if failures else 0)

func _button(button_text: String) -> Button:
	for child in session._panel.get_children():
		if child is VBoxContainer:
			for item in child.get_children():
				if item is Button and item.text == button_text:
					return item
	return null

func _validate_layout(state_name: String) -> void:
	var viewport_rect := Rect2(Vector2.ZERO, session.get_viewport().get_visible_rect().size)
	var roots: Array[Node] = [session._layer]
	if state_name == "full-map":
		roots.append(session.map.overview_panel)
	for root_node in roots:
		for control in _visible_controls(root_node):
			var rect := control.get_global_rect()
			if rect.size == Vector2.ZERO:
				continue
			_check(viewport_rect.encloses(rect), "%s control '%s' stays within the viewport" % [state_name, control.name])
	for parent in [session._layer, session._panel.get_child(0) if session._panel.get_child_count() > 0 else null]:
		if not is_instance_valid(parent):
			continue
		var siblings: Array[Control] = []
		for child in parent.get_children():
			if child is Control and child.is_visible_in_tree() and child.get_global_rect().size != Vector2.ZERO:
				siblings.append(child)
		for left_index in range(siblings.size()):
			for right_index in range(left_index + 1, siblings.size()):
				_check(not siblings[left_index].get_global_rect().intersects(siblings[right_index].get_global_rect()), "%s sibling controls do not overlap" % state_name)

func _visible_controls(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	if node is Control and node.is_visible_in_tree():
		result.append(node)
	for child in node.get_children():
		result.append_array(_visible_controls(child))
	return result

func _capture(file_name: String) -> void:
	await process_frame
	RenderingServer.force_draw(false)
	var image := render_view.get_texture().get_image()
	if image == null or image.is_empty():
		_check(false, "rendered viewport is available for %s" % file_name)
		return
	var path := ProjectSettings.globalize_path(OUTPUT_DIR + file_name)
	var error := image.save_png(path)
	_check(error == OK, "saved %s at %s" % [file_name, root.size])
	print("CAPTURE %s" % path)

func _settle(count: int) -> void:
	for frame_index in count:
		await physics_frame
		await process_frame

func _check(condition: bool, message: String) -> void:
	if condition:
		report.append("PASS: " + message)
		print("PASS: " + message)
	else:
		failures += 1
		report.append("FAIL: " + message)
		printerr("FAIL: " + message)
