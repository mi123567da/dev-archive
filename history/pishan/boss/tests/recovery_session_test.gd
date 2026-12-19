extends SceneTree

const SESSION_SCENE := preload("res://maps/painted_session.tscn")
const SUMMIT_INPUT := preload("integrated_campaign_test.gd").SummitInput
const SAVE := preload("res://maps/painted_save.gd")
const TEST_PATH := "user://painted_session_test_isolated.json"
var checks := 0
var failures := 0
var session: Node2D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if FileAccess.file_exists(TEST_PATH):
		pass # Keep isolated evidence fixture.
	var original := {"progress": {"has_bow": true, "has_axe": false, "has_soul": false, "won": false}, "checkpoints": {"mountain": "bow", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {"gate_permanently_open": true}}
	_check(SAVE.write_save(original, TEST_PATH), "fixture writes only to isolated session path")
	session = SESSION_SCENE.instantiate()
	session.save_path = TEST_PATH
	root.add_child(session)
	await _frames(4)
	var focus := session.get_viewport().gui_get_focus_owner()
	_check(focus is Button and focus.text == "继续旅程", "title focus chooses first enabled option")
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	_check(not session.map.controls.settings_open, "Escape on title cannot open hidden controls settings")
	session.call("_notification", Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var unchanged := SAVE.read_save(TEST_PATH)
	_check(unchanged.ok and unchanged.data.progress.has_bow and unchanged.data.world_state.gate_permanently_open, "initial title exit save cannot overwrite existing campaign")
	_check(not session.journey_initialized, "new session stays uninitialized on title")

	session._confirm_new()
	await process_frame
	var before_confirm := SAVE.read_save(TEST_PATH)
	_check(session._dialog.visible and before_confirm.ok and before_confirm.data.progress.has_bow, "new journey asks before replacing an existing save")
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await _frames(3)
	var fresh := SAVE.read_save(TEST_PATH)
	_check(fresh.ok and not fresh.data.progress.has_bow and session.journey_initialized, "confirmed new journey replaces progress and starts play")

	var map: Node2D = session.map
	map.has_bow = true
	map.player.can_shoot = true
	map.active_region = "mountain"
	if _has_property(map, "checkpoint_keys"):
		map.checkpoint_keys = {"mountain": "bow", "underworld": "underworld_portal"}
	_check(session._save_current(), "active journey saves progress successfully")
	map.enter_trial()
	_check(map.trial_active, "trial can start from the active campaign")
	session._save_and_title()
	_check(session._title_open and map.trial_active, "save and return to title pauses the current trial")
	map.checkpoint_keys.mountain = "spawn" # Deliberate in-memory drift; continue must use the saved safe key.
	session._continue_game()
	await _frames(4)
	_check(not map.trial_active, "continue exits the trial before restoring map play")
	_check(map.has_bow and map.player.can_shoot, "continue restores bow ownership and shooting ability")
	_check(map.player.global_position.distance_to(map.landmark_position("bow")) < 20.0, "continue restores player at the saved safe landmark")
	_check(_has_property(map, "checkpoint_keys") and map.checkpoint_keys.mountain == "bow", "continue restores the landmark checkpoint key")

	session._toggle_menu()
	_check(map.get("session_paused") and map.player.controls_frozen, "journey menu pauses world and player")
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	_check(not session._menu_open and not map.controls.settings_open, "Escape closes journey menu without opening controls settings")
	session._toggle_menu()
	session._open_settings()
	_check(map.controls.settings_open and map.session_paused and map.player.controls_frozen and session.page == "settings", "settings page pauses the world")
	await _key(KEY_TAB, true)
	await _key(KEY_TAB, false)
	_check(session.page == "settings" and session.page_stack == ["journey"], "Tab cannot stack journey menu over settings")
	var pos_before: Vector2 = map.player.global_position
	Input.action_press("move_right")
	await _frames(5)
	Input.action_release("move_right")
	_check(map.player.global_position.distance_to(pos_before) < 1.0, "movement input stays isolated while settings are open")
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	_check(session.page == "journey" and not map.controls.settings_open and map.player.controls_frozen, "closing settings releases only its own pause")
	await _key(KEY_TAB, true)
	await _key(KEY_TAB, false)
	_check(session.page == "game" and not map.player.controls_frozen, "returning to play releases journey pause")
	await _key(KEY_M, true)
	await _key(KEY_M, false)
	await _key(KEY_TAB, true)
	await _key(KEY_TAB, false)
	_check(session.page == "map" and map.map_open and not session._menu_open, "Tab cannot stack journey menu over the world map")
	await _key(KEY_M, true)
	await _key(KEY_M, false)
	_check(session.page == "game" and not map.map_open, "map key returns to gameplay")
	var summit: Dictionary = SAVE.read_save(TEST_PATH).data
	summit.checkpoints.mountain = "summit"
	summit.progress.has_axe = true
	summit.progress.has_soul = true
	map.apply_campaign(summit)
	await SUMMIT_INPUT.play(map, _frames, _check, session._ending)
	_check(map.won and session._ending.visible and map.session_paused, "rescuing mother displays a paused completion dialog")
	_check(SAVE.read_save(TEST_PATH).data.progress.won, "completion persists before presenting the ending")
	session._ending.hide()
	await _frames(2)
	_check(not map.session_paused and not map.player.controls_frozen, "closing completion feedback restores exploration")
	await SUMMIT_INPUT.revisit(map, _frames, _check)
	_check(not session._ending.visible, "revisiting the summit does not repeat the ending dialog")
	session.save_path = TEST_PATH + "/missing_parent/session.json"
	_check(not session._save_current() and session._save_error.visible, "failed save is reported in the game UI")
	session.queue_free()
	await process_frame
	pass # Keep isolated evidence fixture.
	print("PAINTED_SESSION_COUNTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await process_frame

func _check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)

func _has_property(object: Object, property_name: String) -> bool:
	for property in object.get_property_list():
		if String(property.name) == property_name:
			return true
	return false
