extends SceneTree
const SCENE := preload("res://maps/painted_map.tscn")
const OUTPUT_DIR := "res://generatedpreviews/painted-wall"
var map: Node2D
var player: CharacterBody2D
var failures := 0
var report_lines: PackedStringArray = []
var initial_sha := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	initial_sha = _sha()
	_note("DATA_SHA256=" + initial_sha)
	map = SCENE.instantiate()
	root.add_child(map)
	await _step(12)
	player = map.get("player")
	var rocks := 0
	var excluded := 0
	for solid in map.map_data.solids:
		var body: StaticBody2D = map.bodies[String(solid.id)]
		if solid.kind == "rock":
			rocks += 1
			_check(bool(body.get_meta("wall_climbable", false)), "true rock body enables climbing: " + String(solid.id))
		elif solid.kind == "bridge":
			excluded += 1
			_check(not bool(body.get_meta("wall_climbable", true)), "thin bridge disables climbing: " + String(solid.id))
	_note("SCENE_AUDIT rocks=%d bridges=%d" % [rocks, excluded])
	await _test_wall("left west summit", Vector2(11.7, 230), 1, "west_summit", 3)
	await _finish_west_summit()
	await _test_wall("right foothill rock", Vector2(521.8, 545), -1, "west_foot_platform", 3)
	# The old central wall and its squeeze route were intentionally cleared
	# for the revised visible stairs. Keep real-wall checks above, and verify
	# the replacement's physical contract rather than an obsolete wall fixture.
	await _test_repair_stairs()
	_release()
	_note("FINAL_DATA_SHA256=" + _sha())
	_check(initial_sha == _sha(), "collision data remains stable throughout this test run")
	var report := FileAccess.open(OUTPUT_DIR + "/wall-test-report.txt", FileAccess.WRITE)
	report.store_string("\n".join(report_lines))
	quit(0 if failures == 0 else 1)

func _test_repair_stairs() -> void:
	var flight: Dictionary = {}
	for solid in map.map_data.solids:
		if String(solid.id) == "repair_flight_001": flight = solid
	_check(not flight.is_empty(), "revised central route exposes a visible stair flight")
	if flight.is_empty(): return
	var feet: Vector2 = (map.pixel_to_world(flight.surface[0])+map.pixel_to_world(flight.surface[1]))/2
	_release()
	player.global_position = feet-Vector2(0,16)
	player.reset_air_jumps()
	map.active_region = "mountain"
	await _step(20)
	var support: StaticBody2D = map.standing_body()
	_check(player.is_on_floor() and support == map.bodies[String(flight.id)], "new stair supports the existing player on its visible upper face")
	var before: Vector2 = player.global_position
	Input.action_press("move_down")
	Input.action_press("jump")
	await _step(2)
	Input.action_release("jump")
	Input.action_release("move_down")
	await _step(12)
	_check(player.global_position.y>before.y+10 and map.standing_body()!=map.bodies[String(flight.id)], "down plus fresh jump passes below the visible stair using native player physics")
	_check(float(player.get("_wall_cling_time"))==0.0, "semi-solid repair stairs never grant a rock wall cling")

func _test_wall(tag: String, source_feet: Vector2, direction: int, expected: String, count: int) -> void:
	_release()
	player.global_position = source_feet * map.map_scale
	player.reset_air_jumps()
	map.active_region = "mountain"
	var recoveries_before: int = map.recoveries
	_action(&"move_right" if direction > 0 else &"move_left", true)
	var attached := false
	for frame in 35:
		await _step(1)
		if float(player.get("_wall_cling_time")) > 0.03:
			attached = true
			break
	_check(attached and _solid_id() == expected, "%s contacts real wall from its bottom: pos=%s solid=%s expected=%s" % [tag, player.global_position, _solid_id(), expected])
	if not attached:
		_note("SETUP_DIAGNOSTIC tag=%s velocity=%s floor=%s recoveries=%d" % [tag, player.velocity, player.is_on_floor(), map.recoveries - recoveries_before])
		return
	var last_y := player.global_position.y
	_note("START tag=%s feet=%s source_feet=%s solid=%s" % [tag, player.global_position, player.global_position / map.map_scale, _solid_id()])
	for cycle in count:
		_action(&"jump", true)
		await _step(1)
		_action(&"jump", false)
		var impulse := player.velocity.y < -400.0 and player.velocity.x * direction < -100.0
		attached = false
		for frame in 55:
			await _step(1)
			if float(player.get("_wall_cling_time")) > 0.03 and float(player.get("_wall_control_lock")) <= 0.0:
				attached = true
				break
		var gain := last_y - player.global_position.y
		_check(impulse and attached and gain > 20.0, "%s kick=%d reattached=%s gain=%.2f feet=%s source=%s solid=%s floor=%s" % [tag, cycle + 1, attached, gain, player.global_position, player.global_position / map.map_scale, _solid_id(), player.is_on_floor()])
		last_y = player.global_position.y
		if not attached:
			break
	_check(map.recoveries == recoveries_before, "%s climbs without fall recovery or intermediate position assignments" % tag)
	_release()

func _actual_main_stair_approach() -> void:
	_release()
	player.global_position = Vector2(1010,323) * map.map_scale - Vector2(0,2)
	player.reset_air_jumps()
	await _step(8)
	var recoveries_before: int = map.recoveries
	_check(player.is_on_floor(), "actual main stair approach begins on mother court ground")
	# The source route's (981,291) is outside the stair's x=979 edge.
	# Aim the feet inside the actual last step, with room for a 30px body.
	for point in [Vector2(976,288), Vector2(947,260), Vector2(883,239)]:
		var target: Vector2 = point * map.map_scale
		var reached := false
		var last_jump_frame := -100
		var jumps := 0
		var previous := player.global_position
		var stalled_frames := 0
		for frame in 320:
			_action(&"jump", false)
			_action(&"move_left", false)
			_action(&"move_right", false)
			var dx := target.x - player.global_position.x
			var dy := target.y - player.global_position.y
			if absf(dx) > 12.0 or dy < -20.0:
				_action(&"move_right" if dx > 0.0 else &"move_left", true)
			if player.is_on_floor() and player.global_position.distance_to(target) < 65.0:
				reached = true
				break
			stalled_frames = stalled_frames + 1 if player.global_position.distance_to(previous) < 1.0 else 0
			previous = player.global_position
			var wall_window := float(player.get("_wall_cling_time")) > 0.03
			var ground_jump := player.is_on_floor() and dy < -20.0 and (absf(dx) < 300.0 or stalled_frames > 10)
			var second_jump := not player.is_on_floor() and player.velocity.y > -70.0 and int(player.get("jumps_used")) < 2 and dy < -20.0
			if frame - last_jump_frame >= 8 and (ground_jump or second_jump or (wall_window and dy < -20.0)):
				_action(&"jump", true)
				last_jump_frame = frame
				jumps += 1
			await _step(1)
			if map.recoveries != recoveries_before:
				break
		_check(reached, "actual main stair waypoint=%s reached=%s feet=%s source=%s floor=%s inputs=%d support=%s recoveries=%d" % [point, reached, player.global_position, player.global_position / map.map_scale, player.is_on_floor(), jumps, String(map.standing_body().get_meta("id", "")) if map.standing_body() != null else "", map.recoveries - recoveries_before])
		if not reached:
			break
	_release()

func _alternative_upper_wall() -> void:
	# Continue from the actual lower-top route stall, with no relocation.
	_action(&"move_left", true)
	var last_jump_frame := -100
	var kicks := 0
	var reached := false
	var recoveries_before: int = map.recoveries
	for frame in 500:
		_action(&"jump", false)
		var wall_window := float(player.get("_wall_cling_time")) > 0.03
		var second_jump := not player.is_on_floor() and player.velocity.y > -70.0 and int(player.get("jumps_used")) < 2
		if frame - last_jump_frame >= 8 and (player.is_on_floor() or wall_window or second_jump):
			_action(&"jump", true)
			last_jump_frame = frame
			kicks += 1
		await _step(1)
		var support: StaticBody2D = map.standing_body()
		if player.is_on_floor() and support != null and String(support.get_meta("id", "")) == "central_upper_waterfall" and player.global_position.y < 160.0 * map.map_scale:
			reached = true
			break
		if map.recoveries != recoveries_before:
			break
	_check(reached and map.recoveries == recoveries_before,
		"alternate main high route climbs actual upper waterfall instead of squeezing under tip: inputs=%d feet=%s source=%s floor=%s support=%s" % [kicks, player.global_position, player.global_position / map.map_scale, player.is_on_floor(), String(map.standing_body().get_meta("id", "")) if map.standing_body() != null else ""])
	_release()

func _finish_west_summit() -> void:
	_action(&"move_right", true)
	var extra_kicks := 0
	var reached_top := false
	var jump_held := false
	var recoveries_before: int = map.recoveries
	for frame in 350:
		if jump_held:
			_action(&"jump", false)
			jump_held = false
		elif float(player.get("_wall_cling_time")) > 0.03 and player.velocity.y >= -50.0:
			_action(&"jump", true)
			jump_held = true
			extra_kicks += 1
		await _step(1)
		var support: StaticBody2D = map.standing_body()
		if player.is_on_floor() and support != null and String(support.get_meta("id", "")) == "west_summit":
			reached_top = true
			break
		if map.recoveries != recoveries_before:
			break
	_check(reached_top and map.recoveries == recoveries_before,
		"west summit climbs from true wall bottom to true summit floor: extra_kicks=%d feet=%s source=%s floor=%s" % [extra_kicks, player.global_position, player.global_position / map.map_scale, player.is_on_floor()])
	_release()

func _finish_main_climb() -> void:
	# Continue directly from the third genuine main-wall attachment. This loop
	# changes only real input, and never substitutes geometry or player state.
	_action(&"move_left", true)
	var extra_kicks := 0
	var reached_top := false
	var jump_held := false
	var recoveries_before: int = map.recoveries
	for frame in 500:
		if jump_held:
			_action(&"jump", false)
			jump_held = false
		elif float(player.get("_wall_cling_time")) > 0.03 and player.velocity.y >= -50.0:
			_action(&"jump", true)
			jump_held = true
			extra_kicks += 1
			_note("MAIN_EXTRA_KICK %d feet=%s solid=%s" % [extra_kicks, player.global_position, _solid_id()])
		await _step(1)
		if extra_kicks <= 8 and player.get_slide_collision_count() > 0:
			_note("MAIN_CONTACT frame=%d feet=%s velocity=%s lock=%.3f contacts=%s" % [frame, player.global_position, player.velocity, float(player.get("_wall_control_lock")), _collision_summary()])
		if player.is_on_floor() and player.global_position.y <= 240.0 * map.map_scale + 1.0:
			var supporting: StaticBody2D = map.standing_body()
			if supporting != null and String(supporting.get_meta("id", "")) == "central_waterfall_top":
				reached_top = true
				break
		if map.recoveries != recoveries_before:
			break
	_check(reached_top and map.recoveries == recoveries_before,
		"main waterfall reaches its true top with no teleport: extra_kicks=%d feet=%s source=%s floor=%s support=%s" % [extra_kicks, player.global_position, player.global_position / map.map_scale, player.is_on_floor(), String(map.standing_body().get_meta("id", "")) if map.standing_body() != null else ""])
	_release()

func _collision_summary() -> String:
	var contacts: PackedStringArray = []
	for index in range(player.get_slide_collision_count()):
		var collision := player.get_slide_collision(index)
		var collider := collision.get_collider()
		contacts.append("%s normal=%s hit=%s" % [String(collider.get_meta("id", "")), collision.get_normal(), collision.get_position()])
	return "; ".join(contacts)

func _solid_id() -> String:
	for index in range(player.get_slide_collision_count()):
		var collision := player.get_slide_collision(index)
		var body := collision.get_collider()
		if body is StaticBody2D and absf(collision.get_normal().x) >= 0.8:
			return String(body.get_meta("id", ""))
	return ""

func _sha() -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(FileAccess.get_file_as_bytes("res://data/painted_collision.json"))
	return hash.finish().hex_encode()

func _action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)

func _release() -> void:
	for action in [&"move_right", &"move_left", &"jump", &"move_up", &"interact"]:
		_action(action, false)

func _step(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame

func _note(message: String) -> void:
	print(message)
	report_lines.append(message)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
	_note(("PASS " if ok else "FAIL ") + message)
