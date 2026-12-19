extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const CONTROLS_SCRIPT := preload("res://controls_manager.gd")

var failures := 0
var controls_path := "user://controls_test.cfg"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if MAIN_SCENE == null or CONTROLS_SCRIPT == null:
		printerr("FAIL: main scene or controls script failed to load")
		quit(1)
		return
	if FileAccess.file_exists(controls_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(controls_path))
	await _test_controls()
	await _test_main_controls_and_overlays()
	await _test_player_jumps_and_drop()
	if FileAccess.file_exists(controls_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(controls_path))
	if failures == 0:
		print("PASS: configurable controls, double jump, and drop-through landing")
		quit(0)
	else:
		printerr("FAIL: %d controls/platform check(s) failed" % failures)
		quit(1)


func _test_controls() -> void:
	var controls: Variant = Node.new()
	controls.set_script(CONTROLS_SCRIPT)
	controls.settings_path = controls_path
	root.add_child(controls)
	await _settle(2)
	_check(not controls._layer.visible, "hidden settings layer does not cover gameplay")
	_check(not (controls._layer.get_child(0) as Control).is_visible_in_tree(),
		"hidden settings backdrop cannot block input")
	_check(controls.prompt("jump") == "空格", "keyboard prompt names the current default jump key")
	_check(controls.active_device == "keyboard", "keyboard is the initial input device")
	_check(_has_axis_mapping(&"move_left", JOY_AXIS_LEFT_X, -1.0)
		and _has_axis_mapping(&"move_right", JOY_AXIS_LEFT_X, 1.0)
		and _has_axis_mapping(&"move_up", JOY_AXIS_LEFT_Y, -1.0)
		and _has_axis_mapping(&"move_down", JOY_AXIS_LEFT_Y, 1.0),
		"left-stick movement remains mapped to all four directions")
	_check(not controls._joy_buttons.has("settings"), "settings shortcut is not a rebindable action")

	var modal_events: Array[bool] = []
	controls.modal_changed.connect(func(open: bool) -> void: modal_events.append(open))
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_check(controls.settings_open, "Escape opens the controls menu")
	var visible_rect := Rect2(Vector2.ZERO, root.get_viewport().get_visible_rect().size)
	_check(visible_rect.encloses(controls._panel.get_global_rect()),
		"controls menu panel fits inside the viewport")
	_check(not modal_events.is_empty() and modal_events.back(), "opening settings emits modal_changed(true)")

	(controls._key_buttons["jump"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_E, true)
	await _settle(1)
	_emit_key(KEY_E, false)
	_check(controls.prompt("jump") == "空格", "a keyboard binding conflict leaves the previous assignment intact")
	_check(controls._status.text.contains("互动"), "keyboard binding conflict explains the existing assignment")

	(controls._key_buttons["jump"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_check(controls._capturing_action == "", "Escape cancels a pending rebind")
	_check(controls.prompt("jump") == "空格", "canceling a rebind keeps the prior binding")

	(controls._key_buttons["jump"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_CTRL, true)
	await process_frame
	_emit_key_with_modifiers(KEY_U, KEY_MASK_CTRL, true)
	await _settle(1)
	_emit_key_with_modifiers(KEY_U, KEY_MASK_CTRL, false)
	_emit_key(KEY_CTRL, false)
	_check(controls.prompt("jump") == "Ctrl+U", "modifier first then U captures a combined keyboard binding")
	var combined_jump := _key_event(KEY_U)
	combined_jump.ctrl_pressed = true
	_check(InputMap.event_is_action(combined_jump, &"jump"), "combined keyboard rebind updates the active InputMap")
	(controls._key_buttons["interact"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_U, true)
	await _settle(1)
	_emit_key(KEY_U, false)
	_check(controls.prompt("interact") == "E" and controls._status.text.contains("跳跃"),
		"plain U conflicts with another action's Ctrl+U binding")
	(controls._key_buttons["interact"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_CTRL, true)
	await process_frame
	_emit_mouse_button_with_modifiers(MOUSE_BUTTON_LEFT, KEY_MASK_CTRL, true)
	await _settle(1)
	_emit_mouse_button_with_modifiers(MOUSE_BUTTON_LEFT, KEY_MASK_CTRL, false)
	_emit_key(KEY_CTRL, false)
	_check(controls.prompt("interact") == "Ctrl+鼠标左键", "mouse binding retains its modifier in the prompt")
	(controls._key_buttons["shoot"] as Button).pressed.emit()
	await process_frame
	_emit_mouse_button(MOUSE_BUTTON_LEFT, true)
	await _settle(1)
	_emit_mouse_button(MOUSE_BUTTON_LEFT, false)
	_check(controls.prompt("shoot") == "J" and controls._status.text.contains("互动"),
		"plain left mouse conflicts with another action's Ctrl+left mouse binding (prompt=%s status=%s)"
		% [controls.prompt("shoot"), controls._status.text])
	_check(FileAccess.file_exists(controls_path), "keyboard rebind saves to the isolated test settings file")

	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_check(not controls.settings_open, "Escape closes the controls menu")
	_check(not controls._layer.visible, "closing settings hides its backdrop and panel")

	_emit_joy_button(JOY_BUTTON_B, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_B, false)
	_check(controls.active_device == "gamepad", "a simulated controller event selects gamepad prompts")
	_check(controls.prompt("jump") == "A", "gamepad prompt names the current default jump button")
	_emit_joy_button(JOY_BUTTON_START, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_START, false)
	(controls._joy_buttons["jump"] as Button).pressed.emit()
	await process_frame
	_emit_joy_button(JOY_BUTTON_START, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_START, false)
	_check(controls._capturing_action == "" and controls.prompt("jump") == "A",
		"Start cancels a gamepad rebind without changing the fixed settings binding")
	(controls._joy_buttons["jump"] as Button).pressed.emit()
	await process_frame
	_emit_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	_check(controls.prompt("jump") == "RB", "rebinding updates the live gamepad prompt")
	_check(FileAccess.file_exists(controls_path), "gamepad rebind saves to the isolated test settings file")
	_emit_joy_button(JOY_BUTTON_START, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_START, false)
	controls.queue_free()
	await _settle(2)

	var reloaded: Variant = Node.new()
	reloaded.set_script(CONTROLS_SCRIPT)
	reloaded.settings_path = controls_path
	root.add_child(reloaded)
	await _settle(2)
	_check(reloaded.prompt("jump") == "Ctrl+U", "combined keyboard binding loads after recreating the controls manager")
	_check(reloaded.prompt("interact") == "Ctrl+鼠标左键",
		"modified mouse binding loads after recreating the controls manager")
	_emit_joy_button(JOY_BUTTON_B, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_B, false)
	_check(reloaded.prompt("jump") == "RB", "gamepad binding loads after recreating the controls manager")
	reloaded._restore_defaults()
	await _settle(1)
	_emit_key(KEY_Q, true)
	await _settle(1)
	_emit_key(KEY_Q, false)
	_check(reloaded.prompt("jump") == "空格", "restore defaults resets the keyboard prompt")
	_check(reloaded._joy_events["jump"][0].button_index == JOY_BUTTON_A,
		"restore defaults resets the gamepad assignment")
	_check(InputMap.event_is_action(_key_event(KEY_SPACE), &"jump"), "restore defaults restores the runtime InputMap")
	var saved_defaults := ConfigFile.new()
	_check(saved_defaults.load(controls_path) == OK
		and int(saved_defaults.get_value("keyboard", "jump", [])[0].get("physical", 0)) == KEY_SPACE
		and int(saved_defaults.get_value("gamepad", "jump", [])[0].get("button", -1)) == JOY_BUTTON_A,
		"restore defaults writes both device defaults to the isolated settings file")
	reloaded.queue_free()
	await _settle(2)


func _test_player_jumps_and_drop() -> void:
	var map := MAIN_SCENE.instantiate()
	if map == null or map.get_script() == null:
		_check(false, "main scene script is available for player physics tests")
		quit(1)
		return
	root.add_child(map)
	await _settle(3)
	var player: CharacterBody2D = map.get("player")
	if player == null or player.get_script() == null:
		_check(false, "player script is available for player physics tests")
		map.queue_free()
		quit(1)
		return
	var landmarks: Dictionary = map.get("landmarks")
	if not landmarks.has("mother_foot"):
		_check(false, "foothill landmark exists for jump verification")
		map.queue_free()
		return
	var foot_point: Vector2 = landmarks["mother_foot"]
	player.global_position = foot_point
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	await _settle(3)
	_check(player.is_on_floor() and _standing_on_group(player, "solid_terrain"),
		"player settles on the actual solid foothill terrain before jumping")
	if not player.is_on_floor():
		map.queue_free()
		return

	_emit_action(&"jump", true)
	await _settle(1)
	_emit_action(&"jump", false)
	_check(player.get("jumps_used") == 1 and player.velocity.y < -300.0,
		"ground jump consumes the first jump")
	await _settle(16)
	_emit_action(&"jump", true)
	await _settle(1)
	_emit_action(&"jump", false)
	_check(player.get("jumps_used") == 2 and player.velocity.y < -300.0,
		"one air jump consumes the second jump")
	await _settle(12)
	var velocity_before_third: float = player.velocity.y
	_emit_action(&"jump", true)
	await _settle(1)
	_emit_action(&"jump", false)
	_check(player.get("jumps_used") == 2 and player.velocity.y > velocity_before_third - 120.0,
		"a third jump press cannot reset upward velocity")
	var landed := false
	for frame in 180:
		await _settle(1)
		if player.is_on_floor():
			landed = true
			break
	_check(landed and player.get("jumps_used") == 0, "landing resets the available air jumps")
	player.global_position = foot_point
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	await _settle(3)
	var solid_start_y := player.global_position.y
	_emit_action(&"move_down", true)
	_emit_action(&"jump", true)
	await _settle(1)
	_emit_action(&"jump", false)
	_emit_action(&"move_down", false)
	await _settle(5)
	_check(player.global_position.y < solid_start_y - 12.0,
		"down plus jump cannot drop through the solid foothill platform")
	for frame in 150:
		await _settle(1)
		if player.is_on_floor():
			break

	var optional_routes: Array = map.get("exploration_platforms")
	var tested_routes := 0
	for route_id in ["reed_secret_ledge", "echo_secret_ledge"]:
		var drop_route := _find_drop_route(optional_routes, route_id)
		_check(not drop_route.is_empty(), "%s is one of the rare down+jump platforms" % route_id)
		if drop_route.is_empty():
			continue
		tested_routes += 1
		map.set("active_region", "underworld" if route_id == "echo_secret_ledge" else "mountain")
		await _test_drop_route(player, drop_route)
	_check(tested_routes == 2, "both rare down+jump platforms receive a real physics traversal")

	map.queue_free()
	await _settle(2)


func _test_main_controls_and_overlays() -> void:
	var map: Node = MAIN_SCENE.instantiate()
	if map == null or map.get_script() == null:
		_check(false, "main scene script is available for controls integration tests")
		quit(1)
		return
	root.add_child(map)
	await _settle(3)
	var controls: Variant = map.get("controls")
	var player: Variant = map.get("player")
	if controls == null or controls.get_script() == null or player == null or player.get_script() == null:
		_check(false, "main controls and player scripts are available for integration tests")
		map.queue_free()
		quit(1)
		return
	var main_settings_path := "user://main_controls_test.cfg"
	if FileAccess.file_exists(main_settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main_settings_path))
	controls.settings_path = main_settings_path
	controls._restore_defaults()
	await _settle(1)
	player = player as CharacterBody2D
	var hints: Label = map.get("controls_hint")
	var map_close: Label = map.get("map_close_label")
	var portal_a: Label = map.get("portal_sign_a")
	_check(hints.text.contains("空格×2"), "main HUD shows the active double-jump key")

	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_emit_key(KEY_M, true)
	await _settle(1)
	_emit_key(KEY_M, false)
	_check(not map.get("map_open"), "map key is ignored while settings are open")
	var frozen_position: Vector2 = player.global_position
	Input.action_press(&"move_right")
	await _settle(8)
	Input.action_release(&"move_right")
	_check(player.get("controls_frozen") and player.global_position.distance_to(frozen_position) < 1.0,
		"opening main settings freezes gameplay movement")

	(controls._key_buttons["move_up"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_T, true)
	await _settle(1)
	_emit_key(KEY_T, false)
	(controls._key_buttons["map"] as Button).pressed.emit()
	await process_frame
	_emit_key(KEY_N, true)
	await _settle(1)
	_emit_key(KEY_N, false)
	_check(hints.text.contains("T") and hints.text.contains("N"),
		"main HUD prompts refresh when keyboard bindings change")
	_check(map_close.text.contains("N") and portal_a.text.contains("T"),
		"map close and portal signs refresh with the matching new actions")
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_check(not controls.settings_open and not map.get("map_open") and not player.get("controls_frozen"),
		"closing settings restores the player when no other overlay is open")

	_emit_joy_button(JOY_BUTTON_B, true)
	await _settle(1)
	_emit_joy_button(JOY_BUTTON_B, false)
	_check(controls.active_device == "gamepad" and hints.text.contains("十字键上")
		and hints.text.contains("Back"), "main prompts switch automatically to simulated gamepad labels")
	_check(portal_a.text.contains("十字键上"), "portal signs follow the active gamepad")
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	(controls._key_buttons["jump"] as Button).pressed.emit()
	await process_frame
	_emit_mouse_button(MOUSE_BUTTON_LEFT, true)
	await _settle(1)
	_emit_mouse_button(MOUSE_BUTTON_LEFT, false)
	_check(controls.prompt("jump") == "鼠标左键"
		and InputMap.event_is_action(_mouse_event(MOUSE_BUTTON_LEFT), &"jump"),
		"left mouse can be assigned to jump through the main settings menu")
	var close_button: Button
	for candidate in controls._panel.find_children("*", "Button", true, false):
		if (candidate as Button).text.contains("完成"):
			close_button = candidate as Button
			break
	Input.action_press(&"jump")
	close_button.pressed.emit()
	await _settle(2)
	_check(not Input.is_action_pressed(&"jump") and not controls.settings_open,
		"closing settings clears a mouse binding that also maps to jump")
	_check(player.velocity.y > -100.0 and player.get("jumps_used") == 0,
		"closing settings does not pass its click through as an in-game jump (velocity=%s, jumps=%s)"
		% [player.velocity, player.get("jumps_used")])

	_emit_key(KEY_N, true)
	await _settle(1)
	_emit_key(KEY_N, false)
	_check(map.get("map_open") and player.get("controls_frozen"), "custom map key opens and freezes the overview")
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_check(controls.settings_open and map.get("map_open") and player.get("controls_frozen"),
		"settings can open over the map without releasing the pause")
	_emit_key(KEY_N, true)
	await _settle(1)
	_emit_key(KEY_N, false)
	_check(map.get("map_open"), "map key cannot close the overview while settings are open")
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	_check(not controls.settings_open and map.get("map_open") and player.get("controls_frozen"),
		"closing settings preserves the map pause")
	_emit_key(KEY_N, true)
	await _settle(1)
	_emit_key(KEY_N, false)
	_check(not map.get("map_open") and not player.get("controls_frozen"),
		"closing the final overlay restores player control")
	# Closing a settings button must not leak its mouse click into the portal poller.
	controls._restore_defaults()
	var portal_a_position: Vector2 = map.get("landmarks")["portal_a"]
	player.global_position = portal_a_position
	player.velocity = Vector2.ZERO
	await _settle(3)
	_emit_key(KEY_ESCAPE, true)
	await _settle(1)
	_emit_key(KEY_ESCAPE, false)
	(controls._key_buttons["move_up"] as Button).pressed.emit()
	await process_frame
	_emit_mouse_button(MOUSE_BUTTON_LEFT, true)
	await _settle(1)
	_emit_mouse_button(MOUSE_BUTTON_LEFT, false)
	_check(controls.prompt("move_up") == "鼠标左键", "move-up can be rebound to the completion mouse click")
	var portal_close_button: Button
	for candidate in controls._panel.find_children("*", "Button", true, false):
		if (candidate as Button).text.contains("完成"):
			portal_close_button = candidate as Button
			break
	Input.action_press(&"move_up")
	portal_close_button.pressed.emit()
	await _settle(2)
	_check(not controls.consume_world_input_suppression(),
		"main consumes the one-shot world-input suppression before portal polling")
	_check(map.get("active_region") == "mountain"
		and player.global_position.distance_to(portal_a_position) < 100.0,
		"closing settings near portal A does not transfer the player")
	_check(not Input.is_action_pressed(&"move_up"), "closing settings releases the rebound portal action")
	controls._restore_defaults()
	map.queue_free()
	await _settle(2)
	if FileAccess.file_exists(main_settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main_settings_path))


func _test_drop_route(player: CharacterBody2D, upper: Dictionary) -> void:
	var route_id := String(upper.get("id", "optional route"))
	var points: PackedVector2Array = upper.get("points", PackedVector2Array())
	if points.size() < 2:
		_check(false, "%s has a physical segment" % route_id)
		return
	var upper_point: Vector2 = points[0].lerp(points[points.size() - 1], 0.5)
	var upper_y := upper_point.y
	player.global_position = Vector2(upper_point.x, upper_y - 2.0)
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	await _settle(4)
	_check(player.is_on_floor() and _standing_platform_id(player) == route_id,
		"%s test begins grounded on its one-way platform" % route_id)
	if not player.is_on_floor() or _standing_platform_id(player) != route_id:
		printerr("FAIL: %s platform setup diagnostic target=%s actual=%s floor=%s supporting=%s" % [route_id, upper_point, player.global_position, player.is_on_floor(), _standing_platform_id(player)])
		return
	_emit_action(&"move_down", true)
	_emit_action(&"jump", true)
	await _settle(1)
	_emit_action(&"jump", false)
	_emit_action(&"move_down", false)
	await _settle(12)
	_check(player.global_position.y > upper_y + 28.0 and player.velocity.y > 0.0,
		"%s down+jump falls below the supporting platform" % route_id)
	var jumps_after_drop: int = player.get("jumps_used")
	_emit_action(&"jump", true)
	await _settle(1)
	_emit_action(&"jump", false)
	_check(jumps_after_drop == 2 and player.velocity.y > 0.0,
		"%s drop does not grant an air jump" % route_id)
	var landed_on_solid := false
	for frame in 120:
		await _settle(1)
		if player.is_on_floor() and _standing_on_group(player, "solid_terrain"):
			landed_on_solid = true
			break
	_check(landed_on_solid,
		"%s drop lands on the next solid floor" % route_id)
	_check(player.global_position.y > upper_y + 60.0,
		"%s player stops at solid ground below the ledge" % route_id)
	var active_drop_states: Array = player.get("_drop_platforms")
	print("DROP_CLEANUP_RESULT route=%s pos=%s upper_y=%.1f floor=%s states=%s" % [route_id, player.global_position, upper_y, player.is_on_floor(), active_drop_states])
	_check(active_drop_states.is_empty(),
		"%s clears its drop-through collision exception after passing" % route_id)


func _find_drop_route(routes: Array, route_id: String) -> Dictionary:
	for route in routes:
		if not route is Dictionary or String(route.get("id", "")) != route_id \
				or not bool(route.get("drop_through", route.get("one_way", false))):
			continue
		var points: Variant = route.get("points")
		if points is PackedVector2Array and points.size() >= 2:
			return route
	return {}


func _standing_on_group(player: CharacterBody2D, group_name: String) -> bool:
	if not player.is_on_floor():
		return false
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is Node and collider.is_in_group(group_name):
			return true
	var query := PhysicsRayQueryParameters2D.create(
		player.global_position + Vector2(0.0, -3.0),
		player.global_position + Vector2(0.0, 14.0),
	)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_2d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider is Node and hit.collider.is_in_group(group_name)


func _has_axis_mapping(action: StringName, axis: JoyAxis, value: float) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion and event.axis == axis \
				and is_equal_approx(event.axis_value, value):
			return true
	return false


func _standing_platform_id(player: CharacterBody2D) -> String:
	if not player.is_on_floor():
		return ""
	var query := PhysicsRayQueryParameters2D.create(
		player.global_position + Vector2(0.0, -3.0),
		player.global_position + Vector2(0.0, 14.0),
	)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not hit.collider is StaticBody2D:
		return ""
	return String(hit.collider.get_meta("platform_id", ""))


func _emit_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _emit_key_with_modifiers(key: Key, modifiers: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.ctrl_pressed = (modifiers & KEY_MASK_CTRL) != 0
	event.alt_pressed = (modifiers & KEY_MASK_ALT) != 0
	event.shift_pressed = (modifiers & KEY_MASK_SHIFT) != 0
	event.meta_pressed = (modifiers & KEY_MASK_META) != 0
	event.pressed = pressed
	Input.parse_input_event(event)


func _key_event(key: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	return event


func _emit_joy_button(button_index: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button_index
	event.pressed = pressed
	Input.parse_input_event(event)


func _emit_mouse_button(button_index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	Input.parse_input_event(event)


func _emit_mouse_button_with_modifiers(button_index: MouseButton, modifiers: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.ctrl_pressed = (modifiers & KEY_MASK_CTRL) != 0
	event.alt_pressed = (modifiers & KEY_MASK_ALT) != 0
	event.shift_pressed = (modifiers & KEY_MASK_SHIFT) != 0
	event.meta_pressed = (modifiers & KEY_MASK_META) != 0
	event.pressed = pressed
	Input.parse_input_event(event)


func _mouse_event(button_index: MouseButton) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	return event


func _emit_action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func _settle(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
