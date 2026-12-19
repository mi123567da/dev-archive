extends SceneTree

const SESSION := preload("res://maps/painted_session.tscn")
var session: Node2D
var map: Node2D
var controls: Node
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	print("USER_DATA_DIR=", OS.get_user_data_dir())
	session = SESSION.instantiate()
	session.save_path = "user://stage5_bindings.json"
	root.add_child(session)
	await _ticks(6)
	session._start_new()
	map = session.map
	controls = map.controls
	controls.settings_path = "user://stage5_controls.cfg"
	await _ticks(5)
	map.enter_sword_trial()
	var room: Node2D = map.sword_trial
	await _ticks(5)
	_check(room._hint.text.contains("K"), "sword hint starts with the current default key")
	await _tap(KEY_ESCAPE)
	_check(controls.settings_open and room.paused, "real Escape pauses the encounter for remapping")
	controls._key_buttons.sword.pressed.emit()
	await _tap(KEY_H)
	_check(controls.prompt("sword") == "H", "capturing actual H updates the sword action")
	await _tap(KEY_ESCAPE)
	_check(room._hint.text.contains("按H挥剑"), "active sword encounter immediately reflects a changed key")
	print("OBSERVED_SWORD_HINT=",room._hint.text)
	var pad := InputEventJoypadButton.new()
	pad.device = 0
	pad.button_index = JOY_BUTTON_RIGHT_SHOULDER
	pad.pressed = true
	Input.parse_input_event(pad)
	await _ticks(3)
	pad = pad.duplicate()
	pad.pressed = false
	Input.parse_input_event(pad)
	_check(controls.active_device == "gamepad", "synthetic gamepad input selects controller prompts")
	_check(room._hint.text.contains("按B挥剑") and room._hint.text.contains("Y返回"), "active encounter refreshes hints on input device change")
	print("OBSERVED_PAD_HINT=",room._hint.text)
	await _tap(KEY_ESCAPE)
	controls._key_buttons.sword.pressed.emit()
	await _tap(KEY_TAB)
	_check(controls.prompt("sword") == "H" and controls._capturing_action == "sword", "reserved Tab is rejected instead of consuming the sword control")
	print("OBSERVED_TAB_BINDING=",controls.prompt("sword")," capture=",controls._capturing_action," journey=",session._menu_open)
	await _tap(KEY_ESCAPE)
	if controls.settings_open:
		await _tap(KEY_ESCAPE)
	for action in controls.ACTIONS:
		Input.action_release(action)
	session.queue_free()
	await _ticks(3)
	print("BINDINGS_RESULT checks=",checks," failures=",failures)
	quit(1 if failures else 0)

func _tap(key: int) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	Input.parse_input_event(event)
	await _ticks(2)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await _ticks(2)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS:" if ok else "FAIL:") + message)
