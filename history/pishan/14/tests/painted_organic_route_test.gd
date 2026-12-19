extends SceneTree

const DATA_PATH := "res://data/painted_collision.json"
const BASELINE_PATH := "res://backups/2026-10-24-hd-map/painted_collision.json"
const RELEASE_PATH := "res://tests/fixtures/route-v13.json"
const RELEASE_HASH := "1a7b9873a4212776d0ae3497eff88aebb9d1fd00f7067926b73d302be0d92a32"
const MAP_SCENE := preload("res://maps/painted_map.tscn")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var source:=BASELINE_PATH
	if not FileAccess.file_exists(source):
		source=RELEASE_PATH
		# The portable release never shipped the October development backup.
		# Compare against the signed-off package's routes, never the file under test.
		print("ROUTE_BASELINE packaged v13 navigation snapshot (October backup absent)")
		_check(FileAccess.get_sha256(source)==RELEASE_HASH,"frozen v13 navigation reference is intact")
	var baseline: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(source))
	_check(not data.is_empty() and not baseline.is_empty(), "generated data and independent route reference load")
	if data.is_empty() or baseline.is_empty():
		_finish()
		return
	_check(_routes_match(data, baseline), "all route IDs, waypoint coordinates and shared landing IDs remain unchanged")
	_check(_landmarks_match(data, baseline), "authored landmark positions and shared support IDs remain unchanged")
	var flights: Dictionary = {}
	var landing_ids: Array[String] = []
	for solid in data.solids:
		var id := String(solid.id)
		if id.begins_with("repair_flight_"):
			flights[id] = solid
		elif id.begins_with("repair_landing_"):
			landing_ids.append(id)
	var old_flights: Array[String] = []
	var old_landings: Array[String] = []
	for solid in baseline.solids:
		var id := String(solid.id)
		if id.begins_with("repair_flight_"):
			old_flights.append(id)
		elif id.begins_with("repair_landing_"):
			old_landings.append(id)
	old_flights.sort()
	old_landings.sort()
	landing_ids.sort()
	var new_flight_ids: Array[String] = []
	for id in flights:
		new_flight_ids.append(String(id))
	new_flight_ids.sort()
	_check(new_flight_ids == old_flights and landing_ids == old_landings, "repair flight and shared landing IDs stay stable")
	var masks: Dictionary = {}
	for mask in data.get("repair_corridors", []):
		if mask.has("id"):
			masks[String(mask.id)] = mask
	var max_slope := 0.0
	var min_deviation := INF
	var max_deviation := 0.0
	var malformed := 0
	for id in new_flight_ids:
		var solid: Dictionary = flights[id]
		var surface: Array = solid.surface
		if surface.size() < 4 or not masks.has(id):
			malformed += 1
			continue
		var dx := float(surface[-1][0]) - float(surface[0][0])
		if is_zero_approx(dx):
			malformed += 1
			continue
		var sign := signf(dx)
		for index in range(surface.size() - 1):
			var a: Array = surface[index]
			var b: Array = surface[index + 1]
			var segment_dx := float(b[0]) - float(a[0])
			if segment_dx * sign <= 0.0:
				malformed += 1
				continue
			max_slope = maxf(max_slope, absf(float(b[1]) - float(a[1])) / absf(segment_dx))
		var baseline_slope := (float(surface[-1][1]) - float(surface[0][1])) / dx
		var deviation := 0.0
		for point in surface:
			var linear_y := float(surface[0][1]) + baseline_slope * (float(point[0]) - float(surface[0][0]))
			deviation = maxf(deviation, absf(float(point[1]) - linear_y))
		min_deviation = minf(min_deviation, deviation)
		max_deviation = maxf(max_deviation, deviation)
		if not _polygon_matches(solid, surface):
			malformed += 1
		if not _mask_matches(masks[id], surface):
			malformed += 1
	_check(not new_flight_ids.is_empty(), "route contains generated flight surfaces")
	_check(malformed == 0, "every flight is monotonic, multi-point, and synchronized with its polygon and clearance mask")
	_check(max_slope < 1.0, "all surface segments stay below a 45-degree slope (max %.4f)" % max_slope)
	_check(min_deviation >= 0.7 and max_deviation <= 3.0, "flight curves undulate about 1–3 source pixels (range %.2f–%.2f)" % [min_deviation, max_deviation])
	_check(float(data.clearance_policy.repair_route_clearance_source_pixels) >= 140.0, "curved route clearance retains the established 140-pixel headroom")
	await _test_drop_through()
	_finish()

func _test_drop_through() -> void:
	var map: Node2D = MAP_SCENE.instantiate()
	root.add_child(map)
	await _map_frames(12)
	var player: CharacterBody2D = map.get("player")
	var flight: StaticBody2D = map.bodies["repair_flight_001"]
	var route_surface: Array = flight.get_meta("platform_points")
	var contact: Vector2 = (route_surface[0] + route_surface[1]) * 0.5
	player.global_position = contact - Vector2(0.0, 16.0)
	player.reset_air_jumps()
	map.active_region = "mountain"
	await _map_frames(20)
	var support: StaticBody2D = map.standing_body()
	var grounded := player.is_on_floor() and support == flight
	_check(grounded, "curved flight supports the player on its visible upper face")
	var before: Vector2 = player.global_position
	_action(&"move_down", true)
	_action(&"jump", true)
	await _map_frames(2)
	_action(&"jump", false)
	_action(&"move_down", false)
	await _map_frames(12)
	var dropped: bool = player.global_position.y > before.y + 10.0 and map.standing_body() != flight
	_check(dropped, "down plus fresh jump passes below the curved one-way flight")
	if not dropped:
		printerr("DROP_TRACE before=%s after=%s velocity=%s jumps=%d floor=%s support=%s collisions=%d" % [before, player.global_position, player.velocity, player.jumps_used, player.is_on_floor(), String(map.standing_body().get_meta("id", "")) if map.standing_body() != null else "none", player.get_slide_collision_count()])
	map.queue_free()
	await process_frame

func _map_frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)

func _routes_match(data: Dictionary, baseline: Dictionary) -> bool:
	for route_key in ["main_route", "branch_paths"]:
		var current: Array = data.get(route_key, [])
		var previous: Array = baseline.get(route_key, [])
		if current.size() != previous.size():
			return false
		for index in current.size():
			if current[index].id != previous[index].id:
				return false
			var current_points: Array = current[index].waypoints
			var previous_points: Array = previous[index].waypoints
			if current_points.size() != previous_points.size():
				return false
			for point_index in current_points.size():
				for field in ["pos", "surface_id", "action"]:
					if current_points[point_index].get(field) != previous_points[point_index].get(field):
						return false
	return true

func _landmarks_match(data: Dictionary, baseline: Dictionary) -> bool:
	if data.landmarks.size() != baseline.landmarks.size():
		return false
	for key in baseline.landmarks:
		if not data.landmarks.has(key):
			return false
		if data.landmarks[key].pos != baseline.landmarks[key].pos or data.landmarks[key].surface_id != baseline.landmarks[key].surface_id:
			return false
	return true

func _polygon_matches(solid: Dictionary, surface: Array) -> bool:
	var top: Array = surface.duplicate(true)
	if float(top[0][0]) > float(top[-1][0]):
		top.reverse()
	var polygon: Array = solid.polygon
	if polygon.size() != top.size() * 2:
		return false
	for index in top.size():
		if not _point_matches(polygon[index], top[index][0], top[index][1]):
			return false
		var reverse_index := top.size() * 2 - 1 - index
		if not _point_matches(polygon[reverse_index], top[index][0], top[index][1] + 2.0):
			return false
	return true

func _mask_matches(mask: Dictionary, surface: Array) -> bool:
	var polygon: Array = mask.polygon
	if polygon.size() != surface.size() * 2:
		return false
	var sign := signf(float(surface[-1][0]) - float(surface[0][0]))
	for index in surface.size():
		var point: Array = surface[index]
		var expected_x := float(point[0])
		if index == 0:
			expected_x -= sign * 5.0
		elif index == surface.size() - 1:
			expected_x += sign * 5.0
		if not _point_matches(polygon[index], expected_x, float(point[1]) - 140.0):
			return false
		var reverse_index := surface.size() * 2 - 1 - index
		if not _point_matches(polygon[reverse_index], expected_x, float(point[1]) + 12.0):
			return false
	return true

func _point_matches(point: Array, x: float, y: float) -> bool:
	return is_equal_approx(float(point[0]), x) and is_equal_approx(float(point[1]), y)

func _finish() -> void:
	print("ORGANIC_ROUTE_COUNTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
