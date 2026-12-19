extends SceneTree

# Actual player physics and action input validate session recovery; no hero assets are changed.
const MAIN_SCENE := preload("res://main.tscn")
const SETTINGS_PATH := "user://checkpoint_recovery_test.cfg"
var failures := 0
var checks := 0
var map: Node2D
var player: CharacterBody2D
var marks: Dictionary

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	map = MAIN_SCENE.instantiate()
	root.add_child(map)
	await _frames(3)
	player = map.get("player")
	marks = map.get("landmarks")
	var controls: Variant = map.get("controls")
	controls.settings_path = SETTINGS_PATH
	controls._restore_defaults()
	await _frames(2)
	_check(player != null and map.has_method("_remember_checkpoint"), "runtime exposes physical player and checkpoint API")

	# Fresh session fallbacks remain safe even if neither region has a recorded point.
	map.get("checkpoint_positions").clear()
	map.get("checkpoint_names").clear()
	await _fall("mountain")
	_check(player.global_position.distance_to(marks.mother_foot) < 15.0 and _solid_ground(), "first mountain fall uses SPAWN and settles on solid ground")
	await _fall("underworld")
	_check(player.global_position.distance_to(marks.portal_b) < 15.0 and _solid_ground(), "first underworld fall uses B entrance and settles on solid ground")
	map.set("active_region", "mountain")

	# Input reaches the real story handler, and denied prerequisites cannot save progress.
	await _place("bow")
	await _tap(&"interact")
	_check(not map.get("has_bow") and map.get("checkpoint_positions").is_empty(), "denied bow interaction does not create a checkpoint")
	await _place("mother_foot")
	await _tap(&"interact")
	_check(map.get("met_mother") and _solid_ground(), "successful mother interaction begins grounded on solid terrain")
	var foot_saved: Vector2 = map.get("checkpoint_positions").get("mountain", Vector2.INF)
	_check(foot_saved.distance_to(player.global_position) < 4.0, "successful grounded story action records occupied safe foot position")

	# Acquiring bow while airborne must wait for a new physical landing.
	await _place("bow")
	await _tap(&"jump")
	_check(not player.is_on_floor() and player.velocity.y < -300.0, "bow setup executes a real ground jump")
	for frame in 120:
		await _frames(1)
		if player.velocity.y > 0.0 and player.global_position.distance_to(marks.bow) < 75.0:
			break
	_check(not player.is_on_floor(), "bow interaction setup is descending within landmark radius")
	await _tap(&"interact")
	_check(map.get("has_bow") and map.get("checkpoint_positions")["mountain"] == foot_saved, "successful airborne bow interaction does not save an airborne point")
	await _wait_ground()
	await _frames(2)
	var bow_saved: Vector2 = map.get("checkpoint_positions").get("mountain", Vector2.INF)
	_check(_solid_ground() and bow_saved.distance_to(marks.bow) < 30.0 and bow_saved.distance_to(foot_saved) > 1000.0, "deferred bow checkpoint records only after actual solid landing")

	# A solid wall contact near the landmark is not a legal floor.
	var wall := StaticBody2D.new()
	wall.add_to_group("solid_terrain")
	wall.position = marks.bow + Vector2(65.0, -100.0)
	var wall_shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(20.0, 160.0)
	wall_shape.shape = rectangle
	wall.add_child(wall_shape)
	map.add_child(wall)
	await _tap(&"jump")
	Input.action_press(&"move_right")
	await _frames(9)
	Input.action_release(&"move_right")
	_check(player.is_on_wall() and not player.is_on_floor(), "unsafe checkpoint probe has actual wall contact and no ground")
	_check(not map.call("_remember_checkpoint", "bow") and map.get("checkpoint_positions")["mountain"] == bow_saved, "wall contact cannot replace the safe mountain checkpoint")
	wall.queue_free()
	await _frames(2)
	await _fall("mountain")
	_check(player.global_position.distance_to(bow_saved) < 10.0 and bow_saved.distance_to(marks.mother_foot) > 1000.0 and _solid_ground(), "highland fall recovers at bow checkpoint rather than SPAWN")
	await _tap(&"jump")
	_check(not player.is_on_floor() and player.velocity.y < -300.0, "recovered player can immediately jump after settling")

	# Portal relocation retains old CharacterBody contacts until its next physics move.
	await _place("portal_a")
	_check(_solid_ground(), "portal departure begins on real mountain ground")
	map.set("portal_cooldown", 0.0)
	map.call("_transfer_portal", "portal_a")
	_check(not map.call("_remember_checkpoint", "portal_b") and not map.get("checkpoint_positions").has("underworld"), "stale pre-teleport floor contact cannot record B before physics")
	await _wait_ground()
	await _frames(3)
	_check(map.get("active_region") == "underworld" and _solid_ground(), "B arrival has fresh physical solid contact")
	_check(map.get("checkpoint_positions").get("mountain") == bow_saved, "portal A to B preserves the mountain highland checkpoint")
	_check(map.get("checkpoint_positions").get("underworld", Vector2.INF).distance_to(marks.portal_b) < 10.0, "B arrival stores its own region checkpoint")
	map.set("saw_middle", true)
	await _place("soul")
	await _tap(&"interact")
	var soul_saved: Vector2 = map.get("checkpoint_positions").get("underworld", Vector2.INF)
	_check(map.get("has_soul") and soul_saved.distance_to(marks.soul) < 25.0 and _solid_ground(), "successful soul action records independent underworld solid checkpoint")
	await _fall("underworld")
	_check(player.global_position.distance_to(soul_saved) < 10.0 and _solid_ground(), "underworld fall recovers at soul checkpoint instead of entrance")
	_check(map.get("checkpoint_positions")["mountain"] == bow_saved, "underworld recovery does not overwrite mountain checkpoint")
	await _place("portal_b")
	map.set("portal_cooldown", 0.0)
	await _tap(&"move_up")
	await _wait_ground()
	await _frames(3)
	_check(map.get("active_region") == "mountain" and player.global_position.distance_to(marks.portal_a) < 10.0 and _solid_ground(), "fresh portal action returns B to A without wrong-region recovery")
	_check(map.get("checkpoint_positions")["underworld"] == soul_saved, "B to A preserves the underworld soul checkpoint")

	# Pause and a rebound menu completion click cannot leak into portal/world input.
	var before_pause: Vector2 = player.global_position
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	Input.action_press(&"move_right")
	await _frames(8)
	Input.action_release(&"move_right")
	_check(controls.settings_open and player.get("controls_frozen") and player.global_position.distance_to(before_pause) < 1.0, "settings pause holds recovered player position")
	(controls._key_buttons["move_up"] as Button).pressed.emit()
	await process_frame
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	Input.parse_input_event(mouse)
	await _frames(1)
	mouse = InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = false
	Input.parse_input_event(mouse)
	await _frames(1)
	_check(controls.prompt("move_up") == "鼠标左键", "portal action is rebound through actual settings capture")
	var done: Button
	for candidate in controls._panel.find_children("*", "Button", true, false):
		if candidate.text.contains("完成"):
			done = candidate
			break
	Input.action_press(&"move_up")
	done.pressed.emit()
	await _frames(4)
	_check(not controls.settings_open and not Input.is_action_pressed(&"move_up") and map.get("active_region") == "mountain" and player.global_position.distance_to(before_pause) < 5.0 and _solid_ground(), "rebound completion click resumes safely without transfer or terrain penetration")
	controls._restore_defaults()
	map.queue_free()
	await _frames(2)
	if FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	print("CHECKPOINT_COUNTS checks=%d failures=%d" % [checks, failures])
	if failures == 0:
		print("PASS: checkpoint prerequisites, landing, wall/stale-contact guard, region recovery, jump and rebound pause")
	quit(1 if failures else 0)

func _place(key: String) -> void:
	player.global_position = marks[key] + Vector2(0.0, -2.0)
	player.reset_air_jumps()
	await _wait_ground()
	await _frames(2)
	_check(_solid_ground(), "setup %s reaches actual solid terrain" % key)

func _fall(region: String) -> void:
	map.set("active_region", region)
	player.global_position = Vector2(6000.0, 3500.0 if region == "underworld" else 1000.0)
	player.velocity = Vector2(0.0, 900.0)
	await _frames(4)
	await _wait_ground()
	await _frames(2)
	print("RECOVERY region=%s actual=%s grounded=%s" % [region, player.global_position, _solid_ground()])

func _wait_ground() -> void:
	for frame in 150:
		await _frames(1)
		if _solid_ground():
			return
	_check(false, "player lands on solid terrain within 150 physics frames (position=%s)" % player.global_position)

func _solid_ground() -> bool:
	if not player.is_on_floor():
		return false
	var ray := PhysicsRayQueryParameters2D.create(player.global_position + Vector2(0.0, -3.0), player.global_position + Vector2(0.0, 15.0))
	ray.exclude = [player.get_rid()]
	var hit := player.get_world_2d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider is Node and hit.collider.is_in_group("solid_terrain") and hit.normal.dot(Vector2.UP) > 0.6

func _tap(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	await _frames(1)
	event = InputEventAction.new()
	event.action = action
	event.pressed = false
	Input.parse_input_event(event)
	await _frames(1)

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await _frames(1)

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame

func _check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)

