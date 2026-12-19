extends "res://tests/painted_map_traversal_test.gd"

const SESSION := preload("res://maps/painted_session.tscn")
const LANDING_X := [1075.0, 1113.0, 1151.0, 1190.0, 1228.0]
# A forward jump needs about five map pixels to stop with Down at walking speed.
const BRAKE_LEAD_PX := 5.0

func _run() -> void:
	var session := SESSION.instantiate()
	session.save_path = "user://east-ridge-physics.json"
	root.add_child(session)
	await _settle(8)
	session._confirming_new = true
	session._start_new()
	map = session.map
	player = map.player
	await _settle(12)
	var recoveries_before: int = map.recoveries
	var waypoints: Array = _route("central_to_east").waypoints
	_check(map.terrain_v2_active, "the live map uses its baked terrain profile")
	_check(player.is_on_floor() and player.global_position.distance_to(map.landmark_position("spawn")) < 8.0, "fresh session starts on the foothill")
	if not await _walk_east_waypoints(waypoints, 1, 5, recoveries_before):
		_finish()
		return
	_check(map.has_node("EastRidgeLandmarks/ForkSunstone") and map.has_node("EastRidgeLandmarks/MergeSunstone"), "both sunstone signs are mounted in the live map")
	if not await _jump_to(LANDING_X[0], "repair_ridge_step_01"):
		_finish()
		return
	# Aim inside the first gap. Letting go of Right alone carries us to step 2.
	if not await _jump_to(1090.0, "repair_flight_016"):
		_finish()
		return
	await _settle(12)
	var returned: bool = player.is_on_floor() and _support() == "repair_flight_016" and map.recoveries == recoveries_before
	_check(returned, "missed jump from step 1 fell to %s at %s with no recovery reset" % [_support(), player.global_position / map.map_scale])
	if not returned or not await _walk_east_waypoints(waypoints, 4, 5, recoveries_before):
		_finish()
		return
	for index in LANDING_X.size():
		var surface := "repair_ridge_step_%02d" % (index + 1) if index < 4 else "repair_flight_020"
		if not await _jump_to(LANDING_X[index], surface):
			_finish()
			return
		if index == 0:
			_check(true, "first step is reachable again after walking back uphill")
	if await _walk_east_waypoints(waypoints, 9, waypoints.size(), recoveries_before):
		_check(_support() == "repair_landing_027" and map.recoveries == recoveries_before, "arrived at the bow landmark from the foothill via the ridge without repositioning")
		Input.action_press("interact")
		await _settle(2)
		Input.action_release("interact")
		_check(map.has_bow, "interact picks up the bow at the existing summit landmark")
		await _settle(90)
	session.queue_free()
	await _settle(2)
	_finish()

func _walk_east_waypoints(waypoints: Array, first: int, end: int, recoveries_before: int) -> bool:
	for index in range(first, end):
		var waypoint: Dictionary = waypoints[index]
		if not await _navigate(map.pixel_to_world(waypoint.pos), String(waypoint.action), String(waypoint.surface_id), "east:%02d" % index, recoveries_before, waypoint):
			return false
		print("WALK east:%02d %s at %s" % [index, _support(), player.global_position / map.map_scale])
	return true

func _jump_to(target_x_px: float, surface: String) -> bool:
	var start := player.global_position
	var source := _support()
	var brake_x: float = (target_x_px - BRAKE_LEAD_PX) * map.map_scale
	var expected_jumps := 2 if surface == "repair_flight_020" else 1
	Input.action_press("move_right")
	Input.action_press("jump")
	await _settle(1)
	Input.action_release("jump")
	var launched: bool = player.jumps_used == 1 and player.velocity.x > 0 and player.velocity.y < 0
	var jumps := 0
	var air_ticks := 0
	for tick in range(1, 100):
		if player.is_on_floor():
			break
		air_ticks += 1
		jumps = maxi(jumps, player.jumps_used)
		if player.global_position.x >= brake_x and Input.is_action_pressed("move_right"):
			Input.action_release("move_right")
			Input.action_press("move_down")
		# The final leap climbs onto the higher return arm of the ancient path.
		if expected_jumps == 2 and tick == 24:
			Input.action_press("jump")
		elif tick == 25:
			Input.action_release("jump")
		await _settle(1)
	_release()
	var landed := (launched and jumps == expected_jumps and air_ticks > 10
		and player.is_on_floor() and _support() == surface)
	_check(landed, "jump %s → %s over %d airborne ticks (%s → %s), landed on %s, jumps=%d/%d" % [
		source, surface, air_ticks, start / map.map_scale, player.global_position / map.map_scale,
		_support(), jumps, expected_jumps])
	return landed

func _support() -> String:
	var body: StaticBody2D = map.standing_body()
	return String(body.name) if body != null else "air"

func _finish() -> void:
	_release()
	print("East ridge traversal failures: %d" % failures)
	quit(0 if failures == 0 else 1)
