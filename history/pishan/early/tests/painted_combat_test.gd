extends SceneTree

const MAP_SCENE := preload("res://maps/painted_map.tscn")
const TRIAL_SCENE := preload("res://combat/trial_controller.tscn")
var failures := 0
var trial: Node2D
var player: CharacterBody2D
var map: Node2D
var world_state := {}
var shortcut_requests: Array[bool] = []
var return_positions: Array[Vector2] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	map = MAP_SCENE.instantiate()
	root.add_child(map)
	await _frames(8)
	player = map.player
	var original_position: Vector2 = player.global_position
	var original_camera := player.get_node("Camera2D") as Camera2D
	var original_limits := PackedInt32Array([original_camera.limit_left, original_camera.limit_top, original_camera.limit_right, original_camera.limit_bottom])
	trial = TRIAL_SCENE.instantiate()
	map.add_child(trial)
	await _frames(2)
	_check(not trial._hud.visible, "trial HUD stays hidden while the challenge room is inactive")
	trial.set_controls(map.controls)
	trial.returned.connect(func(position: Vector2): return_positions.append(position))
	trial.shortcut_requested.connect(func(): shortcut_requests.append(true))
	trial.enter(player, world_state)
	await _frames(4)
	_check(trial.active and player.get_parent() == trial and player.can_shoot, "enter moves the real player into the isolated trial and enables its attack")
	_check(trial._hud.visible, "enter makes the trial CanvasLayer HUD visible")
	_check(trial._status.text.contains("蓄力"), "guardian displays a visible attack warning before firing")
	_check(trial.gate != null and is_instance_valid(trial.gate), "the visible shortcut gate begins closed")
	_check(player.get_node("Camera2D").zoom.is_equal_approx(Vector2(1.3,1.3)), "room camera zoom covers the isolated trial")
	_check(trial._hint.text.contains(map.controls.prompt("shoot")) and trial._hint.text.contains(map.controls.prompt("interact")), "attack and return hints use the configured controls")

	# Pause with a real arrow in flight: both its timer/motion and the warning clock must stop.
	var j := InputEventKey.new()
	j.physical_keycode = KEY_J
	j.pressed = true
	Input.parse_input_event(j)
	await _frames(3)
	j.pressed = false
	Input.parse_input_event(j)
	await _frames(2)
	var first_bullet := _find_child_in_group(trial, "bullet")
	_check(first_bullet != null and is_instance_valid(first_bullet), "physical J input creates the existing arrow projectile")
	var shot_start: Vector2 = first_bullet.global_position if is_instance_valid(first_bullet) else Vector2.ZERO
	var phase_before_pause: float = trial.attack_phase
	trial.set_paused(true)
	await _frames(20)
	_check(player.controls_frozen and is_equal_approx(trial.attack_phase, phase_before_pause), "trial pause freezes player movement and enemy telegraph timing")
	if is_instance_valid(first_bullet):
		_check(first_bullet.global_position.is_equal_approx(shot_start), "pause freezes an arrow already in flight")
	trial.set_paused(false)
	await _frames(4)
	_check(not player.controls_frozen, "resuming the trial restores player controls")

	# Fire in facing direction using the same mapped shoot action as normal play.
	var damage_events: Array[int] = []
	trial.player_damaged.connect(func(value: int): damage_events.append(value))
	for frame in 360:
		await physics_frame
		await process_frame
		if not damage_events.is_empty():
			break
	_check(not damage_events.is_empty() and damage_events[0] == 2, "telegraphed enemy attack reaches the player and causes damage")
	_check(player.modulate != Color.WHITE, "damage produces a visible red hit flash")
	var after_hit: int = trial.health
	trial._damage_player()
	_check(trial.health == after_hit, "invulnerability frames prevent immediate repeat damage")
	trial.health = 1
	trial.invulnerability = 0.0
	trial._damage_player()
	_check(trial.revived and trial.health == 3, "宝莲灯 revives the player once after the first defeat")
	trial.invulnerability = 0.0
	trial._damage_player()
	trial.invulnerability = 0.0
	trial._damage_player()
	trial.invulnerability = 0.0
	trial._damage_player()
	await _frames(2)
	_check(not trial.active and player.get_parent() == map and player.global_position.is_equal_approx(original_position), "a later defeat ends the trial and returns the player to the map entrance")
	_check(not trial._hud.visible, "trial HUD hides again after failure returns to the map")
	_check(original_camera.zoom.is_equal_approx(Vector2(0.86,0.86)) and PackedInt32Array([original_camera.limit_left, original_camera.limit_top, original_camera.limit_right, original_camera.limit_bottom]) == original_limits and not player.can_shoot, "failure restores camera limits, zoom, and weapon state")

	# Re-enter the unfinished challenge, defeat the guard, and verify the shortcut output.
	trial.enter(player, world_state)
	await _frames(3)
	Input.action_press("shoot")
	await _frames(150)
	Input.action_release("shoot")
	await _frames(3)
	_check(int(trial.guardian.health) < 5, "held shoot input sends real arrows that hit the guardian")
	_check(bool(world_state.get("trial_cleared", false)) and bool(world_state.get("shortcut_open", false)), "destroying the guardian permanently records trial and shortcut completion")
	_check(not is_instance_valid(trial.gate) and trial.trial_won, "victory removes the solid shortcut gate")
	var phase_after_win: float = trial.attack_phase
	await _frames(100)
	_check(trial._enemy_projectiles.is_empty() and is_equal_approx(trial.attack_phase, phase_after_win), "victory stops all enemy firing and attack timing")

	Input.action_press("move_right")
	await _frames(120)
	Input.action_release("move_right")
	await _frames(2)
	_check(shortcut_requests.size() == 1 and not trial.active and player.get_parent() == map, "crossing the open room exit emits the shortcut return signal")
	_check(return_positions.size() >= 2, "ordinary failure and shortcut exits both restore the saved map parent")

	# A cleared room opens in a safe, idle state. Restart only after explicit interaction at the guardian.
	trial.enter(player, world_state)
	await _frames(100)
	_check(trial.trial_won and not trial.guardian.visible and trial._enemy_projectiles.is_empty(), "re-entry after victory does not force a rematch or incoming attacks")
	player.global_position = trial.guardian.global_position + Vector2(0,43)
	player.reset_air_jumps()
	Input.action_press("interact")
	await _frames(1)
	Input.action_release("interact")
	await _frames(2)
	_check(not trial.trial_won and trial.guardian.visible, "interacting beside the cleared guardian explicitly starts a replay")
	player.global_position = Vector2(250,653)
	player.reset_air_jumps()
	Input.action_press("interact")
	await _frames(1)
	Input.action_release("interact")
	await _frames(3)
	_check(not trial.active and player.get_parent() == map, "the interaction beside the entrance returns to the original map position")
	_check(not trial._hud.visible, "trial HUD remains hidden after ordinary exit")
	_check(player.get_node("Camera2D").zoom.is_equal_approx(Vector2(0.86,0.86)), "normal exit restores the camera zoom")
	print("Painted combat failures: %d" % failures)
	quit(0 if failures == 0 else 1)

func _find_child_in_group(node: Node, group_name: String) -> Node:
	for candidate in get_nodes_in_group(group_name):
		if candidate == node or node.is_ancestor_of(candidate):
			return candidate
	return null

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _check(ok: bool, description: String) -> void:
	if ok:
		print("PASS: " + description)
	else:
		failures += 1
		printerr("FAIL: " + description)
