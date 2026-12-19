extends SceneTree
## Original host regression with one presentation assertion updated for the replacement HUD.
const SESSION := preload("res://maps/painted_session.tscn")
const BRIDGE := preload("res://combat/encounters_v2/host_bridge.gd")
const SAVE := preload("res://maps/painted_save.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var session := SESSION.instantiate()
	var path := "user://ui_host_progress.json"
	session.save_path = path
	root.add_child(session)
	await _frames(12)
	session._confirming_new = true
	session._start_new()
	await _frames(8)
	_check(session.journey_initialized and session.page == "game" and not session.map.session_paused, "isolated host save starts an active journey")
	var map: Node2D = session.map
	map.controls.settings_path = "user://ui_host_controls.cfg"
	map.controls._restore_defaults()
	var remapped_sword := InputEventKey.new()
	remapped_sword.physical_keycode = KEY_H
	map.controls._keyboard_events["sword"] = [remapped_sword]
	map.controls._apply_bindings()
	_check(BRIDGE.open(session) == null,"campaign denies encounter before the bow")
	map.has_bow = true
	map.player.can_shoot = true
	map.world_state["kept_test_flag"] = true
	var old_position: Vector2 = map.player.position
	var old_checkpoints: Dictionary = map.checkpoint_positions.duplicate(true)
	var old_recoveries: int = map.recoveries
	var old_mode: int = session.process_mode
	var old_camera: Camera2D = root.get_camera_2d()
	var room: Node2D = BRIDGE.open(session)
	_check(is_instance_valid(room),"bow owner can enter the optional encounter through adapter")
	await _frames(8)
	_check(InputMap.action_has_event("sword", remapped_sword), "optional encounter inherits remapped campaign input")
	_check(not session.visible and not map.get_node("PaintedMapHUD").visible and session.process_mode==Node.PROCESS_MODE_DISABLED,"host terrain, HUD and all gameplay are suspended")
	_check(root.get_camera_2d() == room.battlefield.get_node("EncounterCamera"),"encounter owns its fixed room camera")
	_check(BRIDGE.open(session)==null,"adapter refuses duplicate rooms")
	await _tap(KEY_E)
	# Draw for 8 ticks, then leave 10 for release and recovery. Move into
	# short-draw range of the archer and guardian once the front guard falls.
	var walking := false
	for frame in 800:
		var advance: bool = room.wave == 1 and room.enemies[0].health <= 0 and room.player.position.x < 660.0
		if walking != advance:
			_key(KEY_D, advance)
			walking = advance
		if frame % 18 == 0: _key(KEY_J, true)
		if frame % 18 == 8: _key(KEY_J, false)
		await _frames(1)
		if room.state != "fighting":break
	_key(KEY_J,false)
	if walking: _key(KEY_D, false)
	print("HOST_BOW shots=", room.player.shots_fired, " wave=", room.wave, " hp=", room.health, " state=", room.state)
	_check(room.state=="won" and room.save_success,"real J input wins hosted encounter and reports actual host save result")
	var saved := SAVE.read_save(path)
	_check(saved.ok and saved.data.world_state.get(room.FIRST_WIN_KEY,false) and saved.data.world_state.get("kept_test_flag",false),"first victory merges into actual host campaign save with unrelated flags preserved")
	_check(not saved.data.progress.won and not saved.data.world_state.get("trial_cleared",false),"adapter does not impersonate story or existing trial completion")
	_check(map.player.position == old_position and map.recoveries == old_recoveries and map.checkpoint_positions == old_checkpoints,"host player and checkpoints remain frozen throughout challenge")
	await _tap(KEY_Q)
	await _frames(3)
	_check(not is_instance_valid(room) and session.visible and session._layer.visible and session.hud.visible and session.process_mode==old_mode,"Q frees encounter and restores host rendering and processing")
	_check(InputMap.action_has_event("sword", remapped_sword), "return preserves remapped campaign input")
	_check(root.get_camera_2d()==old_camera,"exit restores the original map camera")
	_check(map.player.position.distance_to(old_position)<4 and map.checkpoint_positions == old_checkpoints,"exit returns at the original map location without replacing checkpoints")
	room = BRIDGE.open(session)
	await _frames(5)
	_check(room.state=="cleared" and room.enemies.is_empty(),"re-entry recognizes persistent optional victory and stays safe")
	await _tap(KEY_E)
	await _frames(8)
	await _tap_pad(JOY_BUTTON_B)
	_check(is_instance_valid(room) and room.state == "fighting", "gamepad B swings sword without exiting the encounter")
	await _tap_pad(JOY_BUTTON_BACK)
	_check(not is_instance_valid(room) and map.world_state.get("mountain_pass_v2_cleared",false),"gamepad Back exits and retains first-win state")
	await session.prepare_exit()
	session.queue_free()
	await _frames(4)
	print("ENCOUNTERS_V2_HOST checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)

func _tap(code: Key) -> void:
	_key(code,true)
	await _frames(1)
	_key(code,false)
	await _frames(2)

func _tap_pad(button: int) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
	await _frames(2)
	event.pressed = false
	Input.parse_input_event(event)
	await _frames(3)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _check(ok: bool, description: String) -> void:
	checks += 1
	if ok:print("PASS: "+description)
	else:
		failures += 1
		printerr("FAIL: "+description)
