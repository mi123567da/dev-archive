extends SceneTree

const SESSION := preload("res://maps/painted_session.tscn")
var session: Node2D
var map: Node2D
var controls: Node
var player: CharacterBody2D
var checks := 0
var failures := 0
var damage: Array[int] = []
const SAVE_PATH := "user://stage5_remap_journey.json"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	print("USER_DATA_DIR=", OS.get_user_data_dir())
	await _open_session(true)
	await _walk_to(map.sword_entry.x)
	await _tap_key(KEY_E)
	var room: Node2D = map.sword_trial
	_check(room.active, "walk and default interaction enter the optional sword encounter")
	await _tap_key(KEY_ESCAPE)
	var phase: float = room.attack_phase
	var position: Vector2 = player.position
	controls._key_buttons.sword.pressed.emit()
	await _tap_key(KEY_H)
	controls._key_buttons.interact.pressed.emit()
	await _tap_key(KEY_R)
	_check(room.paused and player.controls_frozen and room.attack_phase == phase and player.position == position, "remapping pauses movement and enemy attack timers")
	_check(room._hint.text.contains("按H挥剑") and room._hint.text.contains("R返回"), "sword and return prompts update while the encounter is paused")
	_check(room.guardian.health == 5, "capturing attack keys does not damage the enemy")
	controls._key_buttons.sword.pressed.emit()
	await _tap_key(KEY_J)
	_check(controls._capturing_action == "sword" and controls.prompt("sword") == "H", "an occupied bow key cannot overwrite the sword binding")
	for code in [KEY_TAB, KEY_F2]:
		await _tap_key(code)
		_check(controls.prompt("sword") == "H" and controls._capturing_action == "sword" and controls._status.text.contains("Tab"), "fixed menu/debug key rejected: " + OS.get_keycode_string(code))
	await _tap_key(KEY_ESCAPE)
	_check(controls.settings_open and controls.prompt("sword") == "H", "Escape cancels capture without losing the binding")
	await _tap_key(KEY_ESCAPE)
	await _walk_to(500.0)
	player.facing = 1
	await _tap_key(KEY_K)
	_check(room.guardian.health == 5, "the previous sword key no longer attacks after remapping")
	await _tap_key(KEY_H)
	_check(room.guardian.health == 4, "the displayed new sword key performs a real hit")
	await _ticks(30)
	await _tap_key(KEY_ESCAPE)
	await _key(KEY_H, true)
	await _ticks(7)
	await _tap_key(KEY_ESCAPE)
	await _ticks(5)
	_check(room.guardian.health == 4 and room.paused and not controls.settings_open, "a held remapped key keeps combat paused and cannot leak an attack on closing settings")
	await _key(KEY_H, false)
	await _ticks(3)
	_check(not room.paused and room.guardian.health == 4, "releasing the held binding returns to combat without attacking")
	await _tap_key(KEY_H)
	_check(room.guardian.health == 3, "a fresh remapped press works after settings close")
	# Exercise the existing death loop through actual enemy projectiles.
	await _walk_to(250.0)
	room.player_damaged.connect(func(hp: int): damage.append(hp))
	for i in 1200:
		await _ticks(1)
		if not room.active:
			break
	_check(not room.active and room.failed and damage.has(0), "real enemy attacks still revive then return the remapped player on failure")
	print("RETURN_BEFORE_SETTLE hint=", map.hint.text, " message=", map.message.text, " position=", player.position, " active=", map.trial_active, " frozen=", player.controls_frozen)
	# exit() is deferred from the projectile loop. Let the map process its return
	# event and one-frame input suppression before sending a new intentional retry.
	for i in 12:
		if not map.trial_active and map.hint.text.contains("R") and not player.controls_frozen:
			break
		await _ticks(1)
	await _ticks(2)
	print("RETURN_AFTER_SETTLE hint=", map.hint.text, " message=", map.message.text, " position=", player.position, " active=", map.trial_active, " frozen=", player.controls_frozen)
	_check(map.hint.text.contains("R") and not player.can_shoot, "return to the entrance restores map ability state and current interaction prompt")
	await _tap_key(KEY_R)
	_check(room.active and room.health == 3 and room.guardian.health == 5 and room._hint.text.contains("按H挥剑"), "the displayed remapped interaction retries a clean encounter")
	await _tap_key(KEY_ESCAPE)
	controls._joy_buttons.sword.pressed.emit()
	await _pad(JOY_BUTTON_RIGHT_SHOULDER, true)
	await _pad(JOY_BUTTON_RIGHT_SHOULDER, false)
	controls._joy_buttons.interact.pressed.emit()
	await _pad(JOY_BUTTON_LEFT_SHOULDER, true)
	await _pad(JOY_BUTTON_LEFT_SHOULDER, false)
	_check(room._hint.text.contains("按RB挥剑") and room._hint.text.contains("LB返回"), "controller remaps update the paused sword and return prompts")
	await _tap_pad(JOY_BUTTON_START)
	await _walk_to(500.0)
	player.facing = 1
	await _tap_pad(JOY_BUTTON_RIGHT_SHOULDER)
	_check(room.guardian.health == 4 and room._hint.text.contains("按RB挥剑"), "synthetic controller RB performs a real sword hit and displays the matching prompt")
	# Saving inside a live encounter must restore a safe map position.
	session._save_and_title()
	_check(session._title_open and FileAccess.file_exists(SAVE_PATH), "save and title work after keyboard and controller remaps")
	session.queue_free()
	await _ticks(4)
	await _open_session(false)
	_check(controls.prompt("sword") == "H" and controls.prompt("interact") == "R", "fresh session reads the saved keyboard bindings from the isolated default controls path")
	_check(not map.trial_active and not player.controls_frozen and not player.can_shoot and map.shortcuts.text.contains("挥剑 H"), "Continue restores a safe playable map and matching controls HUD")
	await _tap_pad(JOY_BUTTON_RIGHT_SHOULDER)
	_check(controls.prompt("sword") == "RB" and map.shortcuts.text.contains("挥剑 RB"), "saved controller bindings also survive full session recreation")
	# Existing bow ability fixture: validate context exit/restoration, not a new acquisition run.
	map.has_bow = true
	player.can_shoot = true
	map.enter_sword_trial()
	_check(not player.can_shoot and map.sword_trial._hint.text.contains("按RB挥剑"), "re-entering sword practice uses the saved controller prompt and temporarily disables bow")
	map.sword_trial.exit()
	_check(player.can_shoot, "leaving sword practice restores the previously acquired bow")
	map.enter_trial()
	room = map.trial
	await _tap_key(KEY_ESCAPE)
	controls._key_buttons.shoot.pressed.emit()
	await _tap_key(KEY_L)
	_check(room._hint.text.contains("按住L射击") and room._hint.text.contains("R返回"), "bow practice also updates its attack and exit hints during remapping")
	await _tap_key(KEY_ESCAPE)
	var shots: int = player.shots_fired
	await _tap_key(KEY_J)
	_check(player.shots_fired == shots, "the old bow key no longer fires")
	await _tap_key(KEY_L)
	_check(player.shots_fired > shots, "the new displayed bow key fires actual projectiles")
	await _tap_key(KEY_ESCAPE)
	# Long mouse/modifier names are valid remaps and must remain visible.
	controls._key_buttons.shoot.pressed.emit()
	await _mouse(MOUSE_BUTTON_RIGHT, true, true)
	await _mouse(MOUSE_BUTTON_RIGHT, false, true)
	controls._key_buttons.interact.pressed.emit()
	await _modified_key(KEY_ENTER, true)
	await _modified_key(KEY_ENTER, false)
	await _tap_key(KEY_ESCAPE)
	await _ticks(8)
	print("BOW_HINT_RECT=",room._hint.get_global_rect()," MIN=",room._hint.get_combined_minimum_size())
	_check(room._hint.text.contains("Ctrl+Alt+Shift+鼠标右键") and room._hint.text.contains("Ctrl+Alt+Shift+回车"), "full mouse and modifier binding names appear in bow practice")
	_check(room._hint.get_global_rect().end.x <= 1256.0 and room._hint.get_global_rect().end.y <= 720.0, "long valid binding prompts stay inside the gameplay viewport")
	shots = player.shots_fired
	await _mouse(MOUSE_BUTTON_RIGHT, true, true)
	await _ticks(4)
	await _mouse(MOUSE_BUTTON_RIGHT, false, true)
	_check(player.shots_fired > shots, "the displayed modified mouse binding fires actual bow projectiles")
	room.exit()
	await _ticks(6)
	var bounds := root.get_visible_rect()
	var keys: Rect2 = session.hud_help.get_global_rect()
	var objective: Rect2 = session.hud_task.get_global_rect()
	print("MAP_KEYS_RECT=",keys," OBJECTIVE=",objective," VIEW=",bounds)
	_check(session.hud_help.is_visible_in_tree() and session.hud_help.text.contains(controls.prompt("map")) and bounds.encloses(keys) and not keys.intersects(objective) and not keys.intersects(session._journey_button.get_global_rect()), "visible map controls follow bindings and stay clear of objective and menu")
	# Reopening the completed bow room must not show the former interaction key in its status.
	map.world_state["trial_cleared"] = true
	map.world_state["shortcut_open"] = true
	map.enter_trial()
	await _ticks(5)
	await _tap_pad(JOY_BUTTON_RIGHT_SHOULDER)
	_check(map.trial.trial_won and map.trial._hint.text.contains("LB") and not map.trial._status.text.contains("按R"), "completed bow encounter uses current device hints without a stale victory key")
	map.trial.exit()
	await _ticks(2)
	for action in controls.ACTIONS:
		Input.action_release(action)
	session.queue_free()
	await _ticks(3)
	print("BINDINGS_FLOW_RESULT checks=",checks," failures=",failures)
	quit(1 if failures else 0)

func _open_session(fresh: bool) -> void:
	session = SESSION.instantiate()
	session.save_path = SAVE_PATH
	root.add_child(session)
	await _ticks(6)
	if fresh:
		session._start_new()
	else:
		session._continue_game()
	map = session.map
	controls = map.controls
	player = map.player
	await _ticks(7)

func _walk_to(x: float) -> void:
	for i in 300:
		if absf(player.position.x - x) < 7.0:
			break
		var right: bool = player.position.x < x
		await _key(KEY_D if right else KEY_A, true)
		await _ticks(1)
		await _key(KEY_D if right else KEY_A, false)
	await _ticks(3)

func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await _ticks(1)

func _tap_key(code: int) -> void:
	await _key(code, true)
	await _ticks(1)
	await _key(code, false)
	await _ticks(2)

func _pad(button: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	await _ticks(2)

func _tap_pad(button: int) -> void:
	await _pad(button, true)
	await _pad(button, false)

func _mouse(button: int, pressed: bool, modifiers: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = Vector2(1200, 680)
	event.button_index = button
	event.pressed = pressed
	event.ctrl_pressed = modifiers
	event.alt_pressed = modifiers
	event.shift_pressed = modifiers
	Input.parse_input_event(event)
	await _ticks(2)

func _modified_key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	event.ctrl_pressed = true
	event.alt_pressed = true
	event.shift_pressed = true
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
