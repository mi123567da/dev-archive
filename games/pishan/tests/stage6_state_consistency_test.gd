extends "./recovery_session_test.gd"

func _run() -> void:
	print("ISOLATED_USER_DIR=" + OS.get_user_data_dir())
	var expected_root := OS.get_environment("PISHAN_STATE_TEST_APPDATA").replace("\\", "/")
	if expected_root.is_empty() or not OS.get_user_data_dir().replace("\\", "/").begins_with(expected_root + "/"):
		printerr("FAIL: refusing non-isolated user directory")
		quit(2)
		return
	var safe_path := "user://stage6_synthetic_campaign.json"
	var original := {"progress": {"has_bow": true, "has_axe": false, "has_soul": false, "won": false}, "checkpoints": {"mountain": "bow", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {"sword_encounter_cleared": true}}
	_check(SAVE.write_save(original, safe_path), "synthetic campaign written only to isolated directory")
	session = SESSION_SCENE.instantiate()
	session.save_path = safe_path
	root.add_child(session)
	await _frames(4)
	var original_bytes := FileAccess.get_file_as_bytes(safe_path)
	session._confirm_new()
	await _frames(2)
	_check(session._dialog.visible and session.map.player.controls_frozen, "new journey confirmation keeps title paused")
	session._dialog.canceled.emit()
	session._dialog.hide()
	_check(not session._confirming_new and session._title_open, "cancel new journey clears authorization and retains title")
	_check(FileAccess.get_file_as_bytes(safe_path) == original_bytes, "cancel new journey leaves save bytes unchanged")
	session._continue_game()
	await _frames(4)
	var map: Node2D = session.map
	_check(map.has_bow and map.world_state.sword_encounter_cleared and map.checkpoint_keys.mountain == "bow", "continue after cancellation restores original campaign")
	map.enter_trial()
	await _frames(3)
	var trial: Node2D = map.trial
	var arrow := await _fire_arrow()
	_check(is_instance_valid(arrow), "real shoot action creates an encounter-owned arrow")
	session._toggle_menu()
	var arrow_position: Vector2 = arrow.position
	var remaining: float = arrow.remaining
	var phase: float = trial.attack_phase
	await _frames(6)
	_check(arrow.position == arrow_position and is_equal_approx(arrow.remaining, remaining) and is_equal_approx(trial.attack_phase, phase), "journey pause freezes arrow lifetime and enemy clock")
	session._toggle_menu()
	await _frames(3)
	_check(arrow.position.x > arrow_position.x and not trial.paused, "resume advances the same round without resetting it")
	# Damage injection is an explicit deterministic death fixture. Arrow is real input.
	for hit in 6:
		trial.invulnerability = 0.0
		trial._damage_player()
	await _frames(2)
	_check(trial.failed and trial.revived and not map.trial_active, "second death returns player to map and closes encounter")
	_check(not is_instance_valid(arrow), "death exit removes the previous round's player arrow")
	_check(map.player.get_parent() == map and map.player.can_shoot and not map.player.controls_frozen, "death return restores map parent, bow and controls")
	map.enter_trial()
	await _frames(48)
	_check(trial.active and not trial.failed and not trial.revived and trial.health == 3, "retry resets health, death and revival state")
	_check(trial.guardian.health == 5, "retry guardian takes no damage from previous round's arrow")
	trial.exit()
	await _frames(3)
	map.enter_trial()
	await _frames(3)
	var continue_arrow := await _fire_arrow()
	_check(is_instance_valid(continue_arrow), "second real arrow exists before saving to title")
	session._save_and_title()
	_check(session._title_open and trial.paused, "save and title pauses current encounter")
	session._continue_game()
	await _frames(3)
	_check(not map.trial_active and not map.player.controls_frozen, "continue restores playable map checkpoint")
	_check(not is_instance_valid(continue_arrow), "continue discards transient arrow from abandoned encounter")
	_check(map.has_bow and map.checkpoint_keys.mountain == "bow", "continue preserves saved campaign ownership and checkpoint")
	map.enter_trial()
	await _frames(3)
	var new_arrow := await _fire_arrow()
	session._save_and_title()
	session._confirm_new()
	await _frames(2)
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await _frames(3)
	_check(not map.has_bow and not map.player.can_shoot and map.checkpoint_keys.mountain == "spawn", "confirmed new journey clears previous campaign state")
	_check(not is_instance_valid(new_arrow), "new journey discards old encounter arrow")
	_check(not SAVE.read_save(safe_path).data.progress.has_bow, "new journey persists fresh progress")
	# Failed writes must preserve the active campaign and its existing pause owner.
	session._toggle_menu()
	session.save_path = safe_path + "/missing/save.json"
	_check(not session._save_current() and session._save_error.visible, "invalid synthetic target produces save feedback")
	session._save_error.hide()
	_check(session._menu_open and map.session_paused and map.player.controls_frozen, "dismissed save error retains pre-existing menu pause")
	session.save_path = safe_path
	session._toggle_menu()
	_check(not map.session_paused and not map.player.controls_frozen, "closing final pause owner resumes gameplay")
	session.queue_free()
	await _frames(2)
	print("STAGE6_STATE_COUNTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _fire_arrow() -> Node2D:
	session.map.player.facing = 1
	session.map.player.fire_cooldown = 0.0
	Input.action_press("shoot")
	await _frames(2)
	Input.action_release("shoot")
	for child in session.map.trial.get_children():
		if child.is_in_group("bullet") and not child.is_queued_for_deletion():
			return child
	return null
