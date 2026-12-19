extends SceneTree

const MAP_SCENE := preload("res://maps/painted_map.tscn")
const SETTINGS_PATH := "user://painted_trial_integration_test.cfg"
var failures := 0
var checks := 0
var map: Node2D
var player: CharacterBody2D
var campaign_events: Array[bool] = []
var checkpoint_events: Array[bool] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	map = MAP_SCENE.instantiate()
	root.add_child(map)
	await _frames(8)
	player = map.player
	map.controls.settings_path = SETTINGS_PATH
	map.controls._restore_defaults()
	await _frames(2)
	map.campaign_changed.connect(func(): campaign_events.append(true))
	map.checkpoint_changed.connect(func(): checkpoint_events.append(true))
	var original_camera := player.get_node("Camera2D") as Camera2D
	var original_zoom := original_camera.zoom
	var original_camera_limits := PackedInt32Array([original_camera.limit_left, original_camera.limit_top, original_camera.limit_right, original_camera.limit_bottom])
	_check(not map.has_bow and not map.trial_active, "a fresh campaign starts without the bow and outside the trial")
	_check(not map.trial._hud.visible, "an inactive trial CanvasLayer stays hidden over the map")
	var starting_position: Vector2 = player.global_position
	map.enter_trial()
	await _frames(2)
	_check(not map.trial_active and player.get_parent() == map, "the map denies trial entry before the bow is acquired")
	_check(map.get_node("PaintedMapHUD").visible, "denied entry keeps the map HUD visible")

	# Restore the bow as if the campaign had saved its acquisition.
	var initial_campaign := _campaign({})
	initial_campaign.progress.has_bow = true
	map.apply_campaign(initial_campaign)
	_check(map.has_bow and player.can_shoot, "campaign continuation restores bow ownership and shooting")
	var recoveries_before: int = map.recoveries
	var checkpoints_before: Dictionary = map.checkpoint_positions.duplicate(true)
	var checkpoint_keys_before: Dictionary = map.checkpoint_keys.duplicate(true)
	map.enter_trial()
	await _frames(4)
	_check(map.trial_active and player.get_parent() == map.trial, "acquiring the bow allows the map trial entry")
	_check(map.trial._hud.visible, "the trial HUD appears only after entering the trial")
	_check(not map.get_node("PaintedMapHUD").visible, "the trial hides the painted map HUD")
	_check(map.checkpoint_positions == checkpoints_before and map.checkpoint_keys == checkpoint_keys_before, "trial entry does not replace the map's saved checkpoint")
	_check(map.trial._hint.text.contains(map.controls.prompt("shoot")), "trial hint reflects the connected controls manager")

	# Session pause must freeze both player physics and the live enemy warning timer.
	var room_position: Vector2 = player.global_position
	var phase_before: float = map.trial.attack_phase
	map.set_session_paused(true)
	var frozen_position: Vector2 = player.global_position
	Input.action_press("move_right")
	await _frames(12)
	Input.action_release("move_right")
	_check(map.session_paused and map.trial.paused and player.controls_frozen, "session pause reaches the active trial and freezes the player")
	_check(player.global_position.is_equal_approx(frozen_position) and is_equal_approx(map.trial.attack_phase, phase_before), "session pause freezes player movement and guardian timing")
	# Place the frozen player beyond map recovery limits. The active trial must isolate map recovery/checkpoint polling.
	player.global_position = Vector2(20000, 20000)
	await _frames(4)
	_check(map.recoveries == recoveries_before and map.checkpoint_positions == checkpoints_before and map.checkpoint_keys == checkpoint_keys_before, "the map does not recover or record checkpoints while the trial is active")
	player.global_position = room_position
	player.reset_air_jumps()
	map.set_session_paused(false)
	await _frames(3)
	_check(not map.session_paused and not map.trial.paused and not player.controls_frozen, "resuming the session unfreezes the active trial")
	map.trial.set_paused(true)
	player.global_position = Vector2(20000, 20000)
	await _frames(4)
	_check(map.recoveries == recoveries_before and map.checkpoint_positions == checkpoints_before and map.checkpoint_keys == checkpoint_keys_before, "active trial alone suppresses map recovery and checkpoint polling")
	player.global_position = room_position
	player.reset_air_jumps()
	map.trial.set_paused(false)
	await _frames(2)

	var aim := InputEventMouseMotion.new()
	aim.position = root.get_final_transform() * map.trial.guardian.get_global_transform_with_canvas().origin
	Input.parse_input_event(aim)
	_shoot(true)
	await _frames(65)
	_check(player.archery.drawing and player.archery.charge >= 0.999 and player.shots_fired == 0 and map.trial.guardian.health == 5, "holding J past full draw does not auto-fire")
	await _frames(100)
	_shoot(false)
	await _frames(3)
	_check(map.trial.health < 3 and player.shots_fired == 0 and not map.trial.trial_won, "releasing a draw interrupted by a hit does not shoot")
	for attempt in 8:
		if player.shots_fired >= 5:
			break
		for recovery in 32:
			if player.hero_rig.sprite.animation != &"hurt":
				break
			await _frames(1)
		_shoot(true)
		await _frames(24)
		_shoot(false)
		await _frames(12)
	await _frames(18)
	_check(player.shots_fired == 5 and map.trial.guardian.health == 0, "five released arrows hit the guardian")
	_check(map.trial.trial_won and map.world_state.get("trial_cleared", false) and map.world_state.get("shortcut_open", false), "real arrow input wins the trial and updates permanent map world state")
	_check(not campaign_events.is_empty(), "trial victory emits campaign_changed for saving")
	_check(map.trial._enemy_projectiles.is_empty(), "victory leaves no enemy projectiles active")

	# Walk through the now open exit with the real movement action.
	Input.action_press("move_right")
	for frame in 180:
		await physics_frame
		await process_frame
		if not map.trial_active:
			break
	Input.action_release("move_right")
	await _frames(3)
	var middle: Vector2 = map.landmark_position("mother_mid")
	_check(not map.trial_active and player.get_parent() == map, "crossing the shortcut returns the player to the map scene")
	_check(not map.trial._hud.visible, "shortcut exit hides the trial HUD over the map")
	_check(player.global_position.distance_to(middle) < 12.0, "the open trial exit sends the player to the central trail")
	_check(String(map.checkpoint_keys.mountain) == "mother_mid" and map.checkpoint_positions.mountain.distance_to(middle) < 12.0, "shortcut arrival records the central trail as the mountain checkpoint")
	_check(map.get_node("PaintedMapHUD").visible, "returning from the trial restores the map HUD")
	_check(original_camera.zoom.is_equal_approx(original_zoom) and PackedInt32Array([original_camera.limit_left, original_camera.limit_top, original_camera.limit_right, original_camera.limit_bottom]) == original_camera_limits, "shortcut exit restores the map camera limits and zoom")
	_check(not checkpoint_events.is_empty(), "shortcut arrival emits checkpoint_changed for saving")
	_check(map.recoveries == recoveries_before, "shortcut travel does not trigger a map fall recovery")

	# Simulate continuing a saved campaign while the room is active; apply_campaign must exit safely.
	map.enter_trial()
	await _frames(3)
	var saved_campaign := _campaign(map.world_state.duplicate(true))
	saved_campaign.progress.has_bow = true
	saved_campaign.checkpoints.mountain = "mother_mid"
	map.apply_campaign(saved_campaign)
	await _frames(3)
	_check(not map.trial_active and player.get_parent() == map and map.get_node("PaintedMapHUD").visible, "apply_campaign safely exits an active trial and restores the map view")
	_check(String(map.checkpoint_keys.mountain) == "mother_mid" and player.global_position.distance_to(middle) < 12.0, "continued campaign restores the saved central trail checkpoint")
	_check(map.world_state.get("shortcut_open", false), "continued campaign retains the permanent shortcut state")

	# A fresh map scene using the same campaign data must enter as a safe, idle completed room.
	map.queue_free()
	await _frames(3)
	map = MAP_SCENE.instantiate()
	root.add_child(map)
	await _frames(8)
	map.controls.settings_path = SETTINGS_PATH
	map.controls._restore_defaults()
	map.apply_campaign(saved_campaign)
	await _frames(3)
	player = map.player
	map.enter_trial()
	await _frames(5)
	_check(map.trial_active and map.trial.trial_won and not map.trial.guardian.visible, "a continued fresh scene recognizes the cleared trial without forcing combat")
	_check(map.trial._enemy_projectiles.is_empty() and not is_instance_valid(map.trial.gate), "continued trial keeps the permanent exit open and free of enemy fire")
	map.trial.exit()
	await _frames(3)
	_check(not map.trial_active and player.get_parent() == map and map.get_node("PaintedMapHUD").visible, "continued trial can return cleanly to the map")

	map.queue_free()
	await _frames(2)
	if FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	print("PAINTED_TRIAL_INTEGRATION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _campaign(world: Dictionary) -> Dictionary:
	return {
		"progress": {"has_bow": false, "has_axe": false, "has_soul": false, "won": false},
		"checkpoints": {"mountain": "spawn", "underworld": "underworld_portal"},
		"active_region": "mountain",
		"world_state": world
	}

func _shoot(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_J
	event.pressed = pressed
	Input.parse_input_event(event)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _check(ok: bool, description: String) -> void:
	checks += 1
	if ok:
		print("PASS: " + description)
	else:
		failures += 1
		printerr("FAIL: " + description)
