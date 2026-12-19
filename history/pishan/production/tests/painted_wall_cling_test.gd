extends SceneTree
const SCENE := preload("res://maps/painted_map.tscn")
const OUTPUT_DIR := "res://generatedpreviews/painted-wall"
const RIDGE_STEPS := [
	"repair_ridge_step_01", "repair_ridge_step_02", "repair_ridge_step_03", "repair_ridge_step_04",
]
const TICK := 1.0 / 60.0
const WALL_WINDOW := 0.20
const LAST_WALL_TICK := 11
const EXPIRED_WALL_TICK := 12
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
	_audit_climbable_bodies()
	await _test_wall("left west summit", Vector2(11.7, 230), 1, "west_summit", 3)
	await _finish_west_summit()
	await _test_wall("right foothill rock", Vector2(521.8, 545), -1, "west_foot_platform", 3)
	# The old central wall and its squeeze route were intentionally cleared
	# for the revised visible stairs. Keep real-wall checks above, and verify
	# the replacement's physical contract rather than an obsolete wall fixture.
	await _test_repair_stairs()
	await _test_wall_inputs(Vector2(11.7, 230), 1, "west_summit")
	await _test_wall_inputs(Vector2(521.8, 545), -1, "west_foot_platform")
	for id in RIDGE_STEPS:
		await _test_ridge_step(id)
	_release()
	_note("FINAL_DATA_SHA256=" + _sha())
	_check(initial_sha == _sha(), "collision data remains stable throughout this test run")
	var report := FileAccess.open(OUTPUT_DIR + "/wall-test-report.txt", FileAccess.WRITE)
	report.store_string("\n".join(report_lines))
	quit(0 if failures == 0 else 1)

func _audit_climbable_bodies() -> void:
	var rocks := 0
	var bridges := 0
	var ridge_steps: Array[String] = []
	for solid in map.map_data.solids:
		var id := String(solid.id)
		var body: StaticBody2D = map.bodies.get(id)
		if RIDGE_STEPS.has(id):
			ridge_steps.append(id)
			_check(solid.kind == "rock" and solid.get("one_way") == true and solid.get("wall_climbable") == false,
				"%s data explicitly marks a one-way, non-climbable rock" % id)
			_check(body != null and body.get_meta("one_way", false) == true
				and body.get_meta("drop_through", false) == true and body.get_meta("wall_climbable", true) == false,
				"%s body is one-way, drop-through and non-climbable" % id)
			var has_one_way_polygons := body != null and body.get_child_count() > 0
			if has_one_way_polygons:
				for child in body.get_children():
					has_one_way_polygons = has_one_way_polygons and child is CollisionPolygon2D and child.one_way_collision
			_check(has_one_way_polygons, "%s has only one-way collision polygons" % id)
		elif solid.kind == "rock":
			rocks += 1
			_check(solid.get("one_way", false) == false and solid.get("wall_climbable", false) == true
				and body != null and body.get_meta("one_way", true) == false
				and body.get_meta("wall_climbable", false) == true, "ordinary rock enables climbing: " + id)
		elif solid.kind == "bridge":
			bridges += 1
			_check(body != null and body.get_meta("wall_climbable", true) == false, "thin bridge disables climbing: " + id)
	ridge_steps.sort()
	_check(ridge_steps == RIDGE_STEPS, "scene data contains each of the four specified ridge IDs exactly once")
	_note("SCENE_AUDIT rocks=%d ridge_steps=%d bridges=%d" % [rocks, ridge_steps.size(), bridges])

func _test_wall_inputs(source_feet: Vector2, direction: int, id: String) -> void:
	var toward := &"move_right" if direction > 0 else &"move_left"
	var away := &"move_left" if direction > 0 else &"move_right"
	# Elapsed ticks are counted from the first real contact at 60 Hz.
	for test in [
		["hold", 0, true], ["release", 0, true], ["reverse", 0, true], ["both", 0, true],
		["last_hold", LAST_WALL_TICK, true], ["last_release", LAST_WALL_TICK, true],
		["at_expiry_hold", EXPIRED_WALL_TICK, false], ["at_expiry_release", EXPIRED_WALL_TICK, false],
		["expired", EXPIRED_WALL_TICK + 2, false], ["neutral_then_jump", 0, false],
	]:
		var mode: String = test[0]
		var elapsed: int = test[1]
		var expect_kick: bool = test[2]
		var tag := "%s %s" % [id, mode]
		_release()
		player.global_position = source_feet * map.map_scale
		player.reset_air_jumps()
		map.active_region = "mountain"
		var recoveries_before: int = map.recoveries
		# Let move_and_slide clear the previous case's floor contact after placement.
		await _step(1)
		_action(toward, true)
		for frame in 35:
			await _step(1)
			if float(player.get("_wall_cling_time")) > 0.0:
				break
		var attached := not player.is_on_floor() and _solid_id() == id \
			and is_equal_approx(float(player.get("_wall_cling_time")), WALL_WINDOW)
		_check(attached, "%s starts with a full window on the specified wall" % tag)
		if not attached:
			continue
		await _step(elapsed)
		if mode in ["release", "reverse", "last_release", "at_expiry_release", "neutral_then_jump"]:
			_action(toward, false)
		if mode in ["reverse", "both"]:
			_action(away, true)
		if mode == "neutral_then_jump":
			await _step(1)
		var timer: float = player.get("_wall_cling_time")
		var expected_timer := WALL_WINDOW - elapsed * TICK if expect_kick else 0.0
		var budget_before: int = player.get("jumps_used")
		_check(not player.is_on_floor() and budget_before >= 0 and budget_before < 2
			and (is_equal_approx(timer, expected_timer) if expect_kick else timer == 0.0),
			"%s before jump: timer=%.17f expected=%.17f jumps_used=%d" % [tag, timer, expected_timer, budget_before])
		_action(&"jump", true)
		await _step(1)
		var lock: float = player.get("_wall_control_lock")
		var budget: int = player.get("jumps_used")
		var correct_jump := is_equal_approx(player.velocity.y, -590.0) and float(player.get("_wall_cling_time")) == 0.0
		if expect_kick:
			correct_jump = correct_jump and is_equal_approx(player.velocity.x * direction, -200.0) \
				and is_equal_approx(lock, 0.10) and budget == budget_before
		else:
			correct_jump = correct_jump and player.velocity.x * direction >= 0.0 and lock == 0.0 and budget == budget_before + 1
		_check(correct_jump and map.recoveries == recoveries_before,
			"%s gives %s: velocity=%s lock=%.3f jumps_used=%d" % [tag, "wall kick" if expect_kick else "ordinary air jump", player.velocity, lock, budget])
		if expect_kick and mode == "release":
			_check(player.facing == -direction, "%s neutral kick points away from wall" % tag)
			_action(&"jump", false)
			var first_flight := -1
			var aligned := true
			var kick_x := player.position.x
			for j in range(1,10):
				await _step(1)
				_note("KICK %s tick=%s pos=%s vel=%s face=%s scale=%s pose=%s contact=%s" % [tag,j,player.position,player.velocity,player.facing,player.visual.scale,player.hero_rig.ink.painting,_solid_id()])
				if player.hero_rig.ink.painting == "flight":
					if first_flight < 0:first_flight = j
					aligned = aligned and player.visual.scale.x * direction > 0 and player.facing == -direction
			_check((player.position.x-kick_x)*direction < -10 and first_flight in range(1,9) and aligned,
				"%s wall push transitions into forward-facing flight" % tag)
	_release()

func _test_ridge_step(id: String) -> void:
	var body: StaticBody2D = map.bodies.get(id)
	_check(body != null, "%s is present in the loaded map" % id)
	if body == null:
		return
	var surface: PackedVector2Array = body.get_meta("platform_points", PackedVector2Array())
	_check(surface.size() == 2, "%s has the two endpoints of a stepping surface" % id)
	if surface.size() != 2:
		return
	_release()
	var recoveries_before: int = map.recoveries
	map.active_region = "mountain"
	# Approach the enabled collider below its top edge, before any drop exception.
	player.global_position = surface[0] + Vector2(-28, 10)
	player.reset_air_jumps()
	_action(&"move_right", true)
	var clear_on_approach := true
	for frame in 10:
		await _step(1)
		clear_on_approach = clear_on_approach and _wall_state_clear() and not player.is_on_floor()
	_check(clear_on_approach and player.global_position.x > surface[0].x + 16.0
		and map.recoveries == recoveries_before, "%s allows a real airborne side pass without a cling" % id)
	_release()
	var feet := (surface[0] + surface[1]) / 2.0
	player.global_position = feet - Vector2(0, 16)
	player.reset_air_jumps()
	await _step(12)
	var landed: bool = player.is_on_floor() and map.standing_body() == body
	_check(landed, "%s supports the real player on its upper face" % id)
	if not landed:
		return
	_action(&"move_down", true)
	_action(&"jump", true)
	await _step(1)
	var stayed_clear := _wall_state_clear()
	var dropped := not player.is_on_floor() and int(player.get("jumps_used")) == 2
	_action(&"move_down", false)
	_action(&"jump", false)
	await _step(1)
	stayed_clear = stayed_clear and _wall_state_clear()
	_action(&"move_right", true)
	_action(&"jump", true)
	await _step(1)
	_action(&"jump", false)
	var rejected_jump := player.velocity.y > 0.0 and int(player.get("jumps_used")) == 2
	for frame in 11:
		stayed_clear = stayed_clear and _wall_state_clear()
		await _step(1)
	_check(dropped and rejected_jump and stayed_clear and _wall_state_clear()
		and player.global_position.y > feet.y + 10.0 and map.standing_body() != body
		and map.recoveries == recoveries_before,
		"%s drops through and gives no cling or kick on a fresh jump with exhausted air jumps" % id)
	_release()

func _wall_state_clear() -> bool:
	return float(player.get("_wall_cling_time")) == 0.0 and float(player.get("_wall_control_lock")) == 0.0 \
		and int(player.get("_wall_direction")) == 0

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
		_check(impulse and attached and _solid_id() == expected and gain > 20.0, "%s kick=%d reattached=%s gain=%.2f feet=%s source=%s solid=%s floor=%s" % [tag, cycle + 1, attached, gain, player.global_position, player.global_position / map.map_scale, _solid_id(), player.is_on_floor()])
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
