extends "res://tests/integrated_campaign_test.gd"

func _run() -> void:
	map = SCENE.instantiate()
	root.add_child(map)
	await _settle(12)
	validated_hash = map.collision_source_sha256
	await _continuous_story()
	print("SUMMIT_PLAY failures=%d" % failures)
	if is_instance_valid(session):
		await session.prepare_exit()
	quit(1 if failures else 0)

func _play_summit() -> bool:
	map.controls.settings_path = "user://summit_controls_%d.cfg" % Time.get_ticks_usec()
	session._open_settings()
	session._reset_bindings()
	session._capture("axe_attack", "keyboard")
	await _tap_key(KEY_H)
	session._back()
	await _settle(3)
	for frame in 24:
		if session.hud_hint.is_visible_in_tree() and session.hud_hint.text.contains("H"):
			break
		await _settle(1)
	_check(not player.controls_frozen and map.controls.prompt("axe_attack") == "H" and map.hint.text.contains("H")
		and session.hud_hint.is_visible_in_tree() and session.hud_hint.text.contains("H"),
		"rebinding axe_attack at the summit updates the visible strike hint")
	var swings: int = player.weapons_v2.attack_count
	await _tap_key(KEY_V)
	_check(player.weapons_v2.attack_count == swings and not map.won and not map.central_split.opened and not session._ending.visible,
		"the old V binding cannot start a swing or complete the summit after rebinding")
	return await super._play_summit()

func _tap_key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _settle(2)
