extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const MAX_TRAVEL_FRAMES := 720
const CHECKPOINT_SPACING := 420.0
const CHECKPOINT_TOLERANCE := 55.0

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var map := MAIN_SCENE.instantiate()
	if map == null or map.get_script() == null:
		printerr("FAIL: main scene script failed to instantiate")
		quit(1)
		return
	root.add_child(map)
	await _wait_frames(3)
	var player: CharacterBody2D = map.get("player")
	_check(player != null, "player is created")
	if player == null or player.get_script() == null:
		printerr("FAIL: player script failed to instantiate")
		quit(1)
		return

	await _press_action(&"interact")
	_check(map.get("met_mother"), "mother interaction begins the quest")
	var routes: Array = map.get("main_route_platforms")

	for route_id in ["east_lower", "east_middle", "east_upper"]:
		if not await _walk_route(map, _route_by_id(routes, route_id), false):
			quit(1)
			return
	if not await _walk_to(map, map.get("landmarks")["bow"], "bow pickup approach"):
		quit(1)
		return
	await _press_action(&"interact")
	_check(map.get("has_bow") and player.get("can_shoot"), "real interaction acquires the bow")
	_check(not is_instance_valid(map.get("bow_gate")), "acquiring the bow opens its gate")
	if not map.get("has_bow"):
		quit(1)
		return

	var east_upper := _route_by_id(routes, "east_upper")
	var east_middle := _route_by_id(routes, "east_middle")
	var east_lower := _route_by_id(routes, "east_lower")
	if not await _walk_route(map, east_upper, true):
		quit(1)
		return
	if not await _walk_route(map, east_middle, true):
		quit(1)
		return
	if not await _walk_route(map, east_lower, true):
		quit(1)
		return
	var foot := _route_by_id(routes, "foot_base")
	if not await _walk_route_to_start(map, foot):
		quit(1)
		return
	if not await _walk_foot_to(map, Vector2(5200.0, _surface_y(_route_by_id(routes, "foot_base"), 5200.0)), &"move_left", "west approach"):
		quit(1)
		return
	if not await _walk_route(map, _route_by_id(routes, "west_climb_main"), false):
		quit(1)
		return
	if not await _walk_to(map, map.get("landmarks")["forge"], "forge interaction point"):
		quit(1)
		return
	await _press_action(&"interact")
	_check(map.get("has_axe"), "real interaction at the forge acquires the axe")
	_check(not is_instance_valid(map.get("axe_gate")), "acquiring the axe opens its gate")
	if not map.get("has_axe"):
		quit(1)
		return
	if not await _walk_route(map, _route_by_id(routes, "central_climb_main"), false):
		quit(1)
		return
	await _press_action(&"interact")
	_check(map.get("saw_middle"), "middle peak interaction advances the quest")
	if not map.get("saw_middle"):
		quit(1)
		return

	if not await _walk_route(map, _route_by_id(routes, "central_climb_main"), true):
		quit(1)
		return
	var west := _route_by_id(routes, "west_climb_main")
	if not await _walk_route(map, west, true):
		quit(1)
		return
	if not await _walk_foot_to(map, Vector2(6500.0, _surface_y(_route_by_id(routes, "foot_base"), 6500.0)), &"move_right", "portal A approach"):
		quit(1)
		return
	await _press_action(&"move_up")
	_check(String(map.get("active_region")) == "underworld",
		"↑ transfers the player from portal A to the underworld")
	if String(map.get("active_region")) != "underworld":
		quit(1)
		return
	var portal_b_position: Vector2 = map.get("landmarks")["portal_b"]
	var settled_at_underworld_entry := false
	for frame in 60:
		await physics_frame
		await process_frame
		if player.is_on_floor() and _standing_on_group(player, "solid_terrain") \
				and player.global_position.distance_to(portal_b_position) < 100.0:
			settled_at_underworld_entry = true
			break
	_check(settled_at_underworld_entry
		and player.global_position.distance_to(portal_b_position) < 100.0,
		"portal B arrival settles on the underworld entry route within 60 physics frames")
	if not await _walk_route(map, _route_by_id(routes, "underworld_entry"), false):
		quit(1)
		return
	await _press_action(&"interact")
	_check(map.get("has_soul"), "real interaction at the soul recovers it")
	if not map.get("has_soul"):
		quit(1)
		return
	if not await _walk_route(map, _route_by_id(routes, "underworld_entry"), true):
		quit(1)
		return
	await _press_action(&"move_up")
	_check(String(map.get("active_region")) == "mountain",
		"↑ returns the player from portal B to the mountain")
	if String(map.get("active_region")) != "mountain":
		quit(1)
		return

	if not await _walk_foot_to(map, Vector2(5200.0, _surface_y(_route_by_id(routes, "foot_base"), 5200.0)), &"move_left", "west route approach"):
		quit(1)
		return
	if not await _walk_route(map, _route_by_id(routes, "west_climb_main"), false):
		quit(1)
		return
	if not await _walk_route(map, _route_by_id(routes, "central_climb_main"), false):
		quit(1)
		return
	for route_id in ["summit_lower", "summit_middle", "summit_upper"]:
		if not await _walk_route(map, _route_by_id(routes, route_id), false):
			quit(1)
			return
	if not await _walk_to(map, map.get("landmarks")["summit"], "summit interaction point"):
		quit(1)
		return
	await _press_action(&"interact")
	_check(map.get("won"), "real-input journey completes the full rescue route")
	if failures == 0:
		print("PASS: full quest route traversed with input, following sampled map paths")
		quit(0)
	else:
		printerr("FAIL: %d full route check(s) failed" % failures)
		quit(1)


func _walk_route(map: Node, route: Dictionary, reverse: bool) -> bool:
	if route.is_empty():
		_check(false, "requested route exists")
		return false
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	if points.size() < 2:
		_check(false, "%s has sampled route points" % String(route.get("id", "")))
		return false
	var first_index := points.size() - 1 if reverse else 0
	var last_index := 0 if reverse else points.size() - 1
	var step := -1 if reverse else 1
	return await _walk_route_indices(map, route, first_index, last_index, step)


func _walk_route_to_start(map: Node, route: Dictionary) -> bool:
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	if points.size() < 2:
		return false
	var player: CharacterBody2D = map.get("player")
	var nearest_index := 0
	var nearest_distance := INF
	for index in points.size():
		var distance := points[index].distance_to(player.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_index = index
	return await _walk_route_indices(map, route, nearest_index, 0, -1, false)


func _walk_route_indices(map: Node, route: Dictionary, first_index: int, last_index: int, step: int,
		_force_entry_jump := false) -> bool:
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	if points.size() < 2 or first_index < 0 or last_index < 0 \
			or first_index >= points.size() or last_index >= points.size():
		_check(false, "%s has valid traversal indices" % String(route.get("id", "")))
		return false
	var checkpoint_indices := {first_index: true, last_index: true}
	var jump_source_indices := {}
	var jump_key := "jump_at" if step > 0 else "reverse_jump_at"
	var jump_at: Variant = route.get(jump_key, [])
	if String(route.get("id", "")) == "east_middle":
		print("EAST_MIDDLE_ROUTE jump_key=%s cues=%s points=%d" % [jump_key, jump_at, points.size()])
	if jump_at is Array:
		for takeoff in jump_at:
			if not takeoff is Vector2:
				continue
			var takeoff_index := _nearest_point_index(points, takeoff)
			if points[takeoff_index].distance_to(takeoff) > 2.0:
				continue
			var landing_index := takeoff_index + step
			if landing_index < 0 or landing_index >= points.size():
				continue
			checkpoint_indices[takeoff_index] = true
			checkpoint_indices[landing_index] = true
			jump_source_indices[takeoff_index] = landing_index
	var travelled := 0.0
	var previous: Vector2 = points[first_index]
	var current_index := first_index
	while current_index != last_index:
		var index := current_index + step
		var point: Vector2 = points[index]
		travelled += previous.distance_to(point)
		var previous_dx := point.x - previous.x
		var next_index := index + step
		var reverses_x := false
		if next_index >= 0 and next_index < points.size():
			var next_dx := points[next_index].x - point.x
			reverses_x = absf(previous_dx) > 1.0 and absf(next_dx) > 1.0 \
				and signf(previous_dx) != signf(next_dx)
		if travelled >= CHECKPOINT_SPACING or reverses_x:
			checkpoint_indices[index] = true
			travelled = 0.0
		previous = point
		current_index = index
	var route_indices: Array[int] = []
	for index in checkpoint_indices:
		route_indices.append(int(index))
	route_indices.sort()
	if step < 0:
		route_indices.reverse()
	for index in route_indices:
		var target: Vector2 = points[index]
		var tag := "%s waypoint %d/%d" % [String(route.get("id", "")), route_indices.find(index) + 1, route_indices.size()]
		if not await _walk_to(map, target, tag, _force_entry_jump and index == first_index, false):
			_check(false, "%s reaches every main-route checkpoint by real movement" % String(route.get("id", "")))
			return false
		if jump_source_indices.has(index):
			var landing_index: int = jump_source_indices[index]
			if not await _double_jump_gap(map, points[landing_index], tag + " jump"):
				_check(false, "%s crosses its marked gap" % String(route.get("id", "")))
				return false
	_check(true, "%s traversed to its selected endpoint using player input" % String(route.get("id", "")))
	return true


func _nearest_point_index(points: PackedVector2Array, target: Vector2) -> int:
	var nearest_index := 0
	var nearest_distance := INF
	for index in points.size():
		var distance := points[index].distance_to(target)
		if distance < nearest_distance:
			nearest_index = index
			nearest_distance = distance
	return nearest_index


func _double_jump_gap(map: Node, target: Vector2, tag: String) -> bool:
	var player: CharacterBody2D = map.get("player")
	if player == null or not player.is_on_floor():
		_check(false, "%s starts from a real floor" % tag)
		return false
	var action: StringName = &"move_right" if target.x >= player.global_position.x else &"move_left"
	Input.action_press(action)
	Input.action_press(&"jump")
	await _wait_frames(2)
	Input.action_release(&"jump")
	await _wait_frames(18)
	if player.is_on_floor():
		Input.action_release(action)
		_check(false, "%s remains airborne for its second jump; position=%s target=%s" % [tag, player.global_position, target])
		return false
	Input.action_press(&"jump")
	await _wait_frames(2)
	Input.action_release(&"jump")
	var released := false
	var landed_near_target := false
	for frame in 150:
		await physics_frame
		await process_frame
		if not released and absf(player.global_position.x - target.x) <= 42.0:
			Input.action_release(action)
			released = true
		if player.is_on_floor() and player.global_position.distance_to(target) <= 100.0:
			landed_near_target = true
			break
	Input.action_release(action)
	print("%s landed=%s target=%s position=%s floor=%s" % [
		tag, landed_near_target, target, player.global_position, player.is_on_floor()])
	_check(landed_near_target and int(player.get("jumps_used")) == 0,
		"%s crosses its marked gap with both jumps and lands" % tag)
	return landed_near_target


func _walk_foot_to(map: Node, target: Vector2, _unused_direction: StringName, tag: String) -> bool:
	return await _walk_to(map, target, tag)


func _walk_to(map: Node, target: Vector2, tag: String, force_jump := false,
		report_result := true) -> bool:
	var player: CharacterBody2D = map.get("player")
	var horizontal_delta := target.x - player.global_position.x
	var action: StringName = &"move_right" if horizontal_delta >= 0.0 else &"move_left"
	Input.action_press(action)
	if force_jump and player.is_on_floor():
		Input.action_press(&"jump")
		await _wait_frames(2)
		Input.action_release(&"jump")
	var reached := false
	var movement_released := false
	for frame in MAX_TRAVEL_FRAMES:
		await physics_frame
		await process_frame
		if not movement_released and absf(target.x - player.global_position.x) <= 28.0:
			Input.action_release(action)
			movement_released = true
		if player.is_on_floor() and player.global_position.distance_to(target) <= CHECKPOINT_TOLERANCE:
			reached = true
			break
		var fall_limit := 3020.0 if String(map.get("active_region")) == "underworld" else 820.0
		if player.global_position.y > fall_limit:
			break
	Input.action_release(action)
	await _wait_frames(2)
	if report_result:
		print("%s reached=%s target=%s position=%s floor=%s platform=%s" % [
			tag, reached, target, player.global_position, player.is_on_floor(), _standing_platform_id(player)])
		_check(reached, "%s reached by real movement" % tag)
	elif not reached:
		printerr("FAIL: %s missed %s; pos=%s floor=%s" % [tag, target, player.global_position, player.is_on_floor()])
	return reached


func _standing_on_group(player: CharacterBody2D, group_name: String) -> bool:
	if not player.is_on_floor():
		return false
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is Node and collider.is_in_group(group_name):
			return true
	return false


func _standing_platform_id(player: CharacterBody2D) -> String:
	if not player.is_on_floor():
		return ""
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is StaticBody2D and collider.is_in_group("walkable_platforms"):
			return String(collider.get_meta("platform_id", ""))
	var query := PhysicsRayQueryParameters2D.create(
		player.global_position + Vector2(0.0, -3.0),
		player.global_position + Vector2(0.0, 14.0),
	)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not hit.collider is StaticBody2D:
		return ""
	return String(hit.collider.get_meta("platform_id", ""))


func _route_by_id(routes: Array, route_id: String) -> Dictionary:
	for route in routes:
		if String(route.get("id", "")) == route_id:
			return route
	return {}


func _surface_y(route: Dictionary, x: float) -> float:
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	for index in range(points.size() - 1):
		var a: Vector2 = points[index]
		var b: Vector2 = points[index + 1]
		if x >= minf(a.x, b.x) and x <= maxf(a.x, b.x):
			if is_equal_approx(a.x, b.x):
				return minf(a.y, b.y)
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return route.a.y


func _press_action(action: StringName) -> void:
	Input.action_press(action)
	await _wait_frames(2)
	Input.action_release(action)
	await _wait_frames(2)


func _wait_frames(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
