extends SceneTree

const PLAYER_SCRIPT := preload("res://player.gd")
var failures := 0
var player: CharacterBody2D
var fixture: Node2D
var wall: StaticBody2D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	fixture = Node2D.new()
	root.add_child(fixture)
	wall = _box(Vector2(200, -650), Vector2(40, 1900), true)
	_box(Vector2(0, 320), Vector2(1000, 40), false)
	player = CharacterBody2D.new()
	player.set_script(PLAYER_SCRIPT)
	fixture.add_child(player)
	await _place_at_wall()
	var contact_y := player.position.y
	await _step(6)
	_check(absf(player.position.y - contact_y) < 0.6,
		"airborne contact holds height during the short wall window")
	if failures > 0:
		_finish()
		return
	var timeout_y := player.position.y
	await _step(30)
	_check(player.position.y > timeout_y + 20.0 and player.velocity.y > 0.0
		and player.velocity.y <= 140.1, "expired window slides down at at most 140 without rearming")
	_check(float(player.get("_wall_cling_time")) == 0.0, "persistent contact cannot refresh the window")
	await _place_at_wall()
	var heights: Array[float] = [player.position.y]
	for cycle in 3:
		_action(&"jump", true)
		await _step(1)
		_action(&"jump", false)
		_check(player.velocity.y < -500.0 and player.velocity.x < -100.0,
			"wall kick %d has an upward impulse and leaves the wall" % (cycle + 1))
		var attached := false
		for frame in 40:
			await _step(1)
			if float(player.get("_wall_cling_time")) > 0.0 and float(player.get("_wall_control_lock")) <= 0.0:
				attached = true
				break
		heights.append(player.position.y)
		_check(attached and heights.back() < heights[cycle] - 35.0,
			"same-wall reattachment %d gains height" % (cycle + 1))
	print("WALL_CLIMB_HEIGHTS ", heights)
	await _place_at_wall()
	_action(&"jump", true)
	await _step(75)
	_action(&"jump", false)
	_check(player.position.y > heights[0] - 150.0 and player.velocity.y > 0.0,
		"holding jump produces one kick then sliding, never automatic continuous climbing")
	# Replacing the contacted rock with an adjacent body must not grant a new
	# window unless there was an actual frame of separation.
	await _place_at_wall()
	await _step(15)
	var replacement := _box(Vector2(200, -650), Vector2(40, 1900), true)
	wall.collision_layer = 0
	await _step(3)
	_check(float(player.get("_wall_cling_time")) == 0.0 and player.velocity.y > 0.0,
		"a continuous wall-body seam cannot refresh an expired short stop")
	wall.collision_layer = 1
	replacement.queue_free()
	await _step(2)
	# Mirror the real fixture to verify left-wall input and outward push.
	wall.position.x = -200.0
	_release_inputs()
	player.position = Vector2(-150, 0)
	player.reset_air_jumps()
	player.set("jumps_used", 2)
	_action(&"move_left", true)
	await _step(4)
	_action(&"jump", true)
	await _step(1)
	_action(&"jump", false)
	_check(player.velocity.x > 100.0 and player.velocity.y < -500.0,
		"left-wall kick mirrors its outward push and upward impulse")
	wall.position.x = 200.0
	await _place_at_wall()
	_action(&"move_right", false)
	await _step(5)
	_check(float(player.get("_wall_cling_time")) == 0.0 and player.velocity.y > 0.0,
		"releasing the direction toward the wall detaches immediately")
	await _place_at_wall()
	var freeze_time: float = player.get("_wall_cling_time")
	var freeze_position := player.position
	player.set("controls_frozen", true)
	_action(&"jump", true)
	await _step(20)
	_check(player.position.distance_to(freeze_position) < 0.1
		and is_equal_approx(float(player.get("_wall_cling_time")), freeze_time),
		"pause freezes wall position and short-window time")
	player.set("controls_frozen", false)
	await _step(2)
	_action(&"jump", false)
	_check(player.velocity.y >= 0.0 and float(player.get("_wall_control_lock")) == 0.0,
		"a jump pressed during pause cannot leak into a wall kick")
	_action(&"jump", true)
	await _step(1)
	_action(&"jump", false)
	_check(float(player.get("_wall_control_lock")) > 0.0, "fresh jump after pause still kicks")
	player.reset_air_jumps()
	_check(float(player.get("_wall_control_lock")) == 0.0
		and float(player.get("_wall_cling_time")) == 0.0,
		"teleport/recovery reset clears cling and control lock")
	for excluded in ["ordinary", "one_way", "drop_through", "shape_one_way"]:
		wall.set_meta("wall_climbable", excluded != "ordinary")
		wall.set_meta("one_way", excluded == "one_way")
		wall.set_meta("drop_through", excluded == "drop_through")
		(wall.get_child(0) as CollisionShape2D).one_way_collision = excluded == "shape_one_way"
		await _place_at_wall(false)
		var start_y := player.position.y
		_action(&"jump", true)
		await _step(5)
		_action(&"jump", false)
		_check(float(player.get("_wall_cling_time")) == 0.0 and player.position.y > start_y,
			"%s wall cannot grant a cling or wall jump with air jumps exhausted" % excluded)
	wall.set_meta("wall_climbable", true)
	wall.set_meta("one_way", false)
	wall.set_meta("drop_through", false)
	(wall.get_child(0) as CollisionShape2D).one_way_collision = false
	_release_inputs()
	player.position = Vector2(-200, 298)
	player.reset_air_jumps()
	await _step(5)
	_check(player.is_on_floor(), "ordinary double jump begins on a real floor")
	for jump_number in 2:
		_action(&"jump", true)
		await _step(1)
		_action(&"jump", false)
		_check(int(player.get("jumps_used")) == jump_number + 1 and player.velocity.y < -500.0,
			"ordinary jump %d preserves the two-jump budget" % (jump_number + 1))
		await _step(8)
	var old_velocity := player.velocity.y
	_action(&"jump", true)
	await _step(1)
	_action(&"jump", false)
	_check(player.velocity.y > old_velocity, "ordinary third jump is rejected")
	_release_inputs()
	fixture.queue_free()
	await _step(2)
	_finish()

func _place_at_wall(expect_cling := true) -> void:
	_release_inputs()
	player.position = Vector2(150, 0)
	player.reset_air_jumps()
	player.set("jumps_used", 2)
	_action(&"move_right", true)
	await _step(4)
	if expect_cling and player.get("_wall_cling_time") != null:
		_check(float(player.get("_wall_cling_time")) > 0.0, "fixture contacts an explicitly climbable vertical wall")

func _box(center: Vector2, size: Vector2, climbable: bool) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = center
	body.set_meta("wall_climbable", climbable)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	fixture.add_child(body)
	return body

func _action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)

func _release_inputs() -> void:
	for action in [&"move_left", &"move_right", &"move_down", &"jump"]:
		_action(action, false)

func _step(count: int) -> void:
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
	_release_inputs()
	if failures == 0:
		print("PASS: wall cling, three same-wall climbs, hold rejection, exclusions, pause/reset and double jump")
	else:
		printerr("FAIL: %d wall physics checks" % failures)
	quit(0 if failures == 0 else 1)
