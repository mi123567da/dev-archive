extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const DOWNHILL_START := Vector2(3500.0, -430.0)
const DOWNHILL_END_X := 5050.0

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var map := MAIN_SCENE.instantiate() as Node2D
	_check(map != null and map.get_script() != null, "map loads for downhill jump regression")
	if map == null or map.get_script() == null:
		_finish()
		return
	root.add_child(map)
	await _settle(3)
	var player := map.get("player") as CharacterBody2D
	if player == null or player.get_script() == null:
		_check(false, "player exists for downhill movement")
		_finish()
		return
	# This fixture isolates slope movement; gate resistance is covered separately.
	var bow_gate: Node = map.get("bow_gate")
	if is_instance_valid(bow_gate):
		bow_gate.queue_free()
		await _settle(2)
	player.global_position = DOWNHILL_START
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	await _settle(5)
	_check(player.is_on_floor() and _standing_on_group(player, "solid_terrain"),
		"controlled setup settles on the west slope's solid floor")
	if not player.is_on_floor():
		_finish()
		return
	var start_position := player.global_position
	var last_jump_frame := -100
	var successful_jumps := 0
	var apex_excursions := 0
	Input.action_press(&"move_right")
	for frame in 440:
		if player.is_on_floor() and frame - last_jump_frame >= 55 and successful_jumps < 4:
			var takeoff_position := player.global_position
			Input.action_press(&"jump")
			await _settle(1)
			Input.action_release(&"jump")
			if player.velocity.y < -300.0:
				successful_jumps += 1
				last_jump_frame = frame
			await _settle(12)
			if player.global_position.y < takeoff_position.y - 60.0:
				apex_excursions += 1
		else:
			await physics_frame
			await process_frame
		if player.global_position.x >= DOWNHILL_END_X:
			break
	Input.action_release(&"move_right")
	for frame in 120:
		await _settle(1)
		if player.is_on_floor():
			break
	print("DOWNHILL_RESULT start=%s final=%s jumps=%d apexes=%d floor=%s" % [start_position, player.global_position, successful_jumps, apex_excursions, player.is_on_floor()])
	_check(successful_jumps >= 2 and apex_excursions >= 2,
		"repeated jump presses produce separate upward impulses on the downhill route")
	_check(player.global_position.x > start_position.x + 1100.0
		and player.global_position.x < DOWNHILL_END_X + 160.0,
		"right input traverses down the west slope without skipping its landing")
	_check(player.global_position.y > start_position.y + 180.0
		and player.is_on_floor() and _standing_on_group(player, "solid_terrain"),
		"downhill travel settles on lower solid terrain")
	map.queue_free()
	await _settle(2)
	_finish()


func _standing_on_group(player: CharacterBody2D, group_name: String) -> bool:
	if not player.is_on_floor():
		return false
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is Node and collider.is_in_group(group_name):
			return true
	return false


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


func _finish() -> void:
	if failures == 0:
		print("PASS: repeated downhill jumps on solid mountain terrain")
		quit(0)
	else:
		printerr("FAIL: %d downhill jump check(s) failed" % failures)
		quit(1)
