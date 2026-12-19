extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const MAX_WAYPOINT_FRAMES := 720

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var map := MAIN_SCENE.instantiate() as Node2D
	_check(map != null and map.get_script() != null, "map instantiates for branch traversal")
	if map == null or map.get_script() == null:
		_finish()
		return
	root.add_child(map)
	await _settle(3)
	var player := map.get("player") as CharacterBody2D
	var geometry: Dictionary = map.get("geometry_data")
	if player == null or player.get_script() == null or geometry.is_empty():
		_check(false, "player and world geometry are available")
		_finish()
		return
	var rooms_by_id := {}
	for room in geometry.get("rooms", []):
		if room is Dictionary:
			rooms_by_id[String(room.get("id", ""))] = room
	var corridors: Array = geometry.get("corridors", [])
	var routes: Dictionary = geometry.get("traversal_routes", {})
	for branch_id in ["east_high_loop", "east_low_loop", "west_upper_loop",
			"central_lower_loop", "underworld_high_loop", "underworld_low_loop"]:
		var passage := _find_corridor(corridors, branch_id)
		var route: Variant = routes.get(branch_id)
		_check(not passage.is_empty() and route is Dictionary,
			"%s has a connecting passage and movement path" % branch_id)
		if passage.is_empty() or not route is Dictionary:
			continue
		var from_id := String(passage.get("from", ""))
		var to_id := String(passage.get("to", ""))
		_check(rooms_by_id.has(from_id) and rooms_by_id.has(to_id),
			"%s joins two named rooms" % branch_id)
		if not rooms_by_id.has(from_id) or not rooms_by_id.has(to_id):
			continue
		var points: Variant = route.get("points")
		if not points is PackedVector2Array or points.size() < 2:
			_check(false, "%s has an ordered movement path" % branch_id)
			continue
		var start_floor := _closest_floor_point(rooms_by_id[from_id], points[0], player)
		var end_floor := _closest_floor_point(rooms_by_id[to_id], points[points.size() - 1], player)
		if not is_finite(start_floor.x) or not is_finite(start_floor.y) \
				or not is_finite(end_floor.x) or not is_finite(end_floor.y):
			_check(false, "%s linked graph rooms expose real solid floor near both endpoints" % branch_id)
			continue
		_check(start_floor.distance_to(points[0]) <= 180.0 and end_floor.distance_to(points[points.size() - 1]) <= 180.0,
			"%s route endpoints physically meet their graph rooms" % branch_id)
		if not await _traverse_branch(map, player, branch_id, route, start_floor):
			continue
		_check(player.global_position.distance_to(end_floor) <= 145.0
			and _standing_on_group(player, "solid_terrain"),
			"%s detour exits onto its connected solid room floor" % branch_id)
	map.queue_free()
	await _settle(2)
	_finish()


func _traverse_branch(map: Node2D, player: CharacterBody2D, branch_id: String,
		route: Dictionary, start_floor: Vector2) -> bool:
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	var jump_at: Variant = route.get("jump_at", [])
	player.global_position = start_floor
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	map.set("active_region", String(route.get("region", "mountain")))
	await _settle(4)
	if not player.is_on_floor() or not _standing_on_group(player, "solid_terrain"):
		printerr("FAIL: %s setup start diagnostic floor_point=%s actual=%s floor=%s solid=%s" % [branch_id, start_floor, player.global_position, player.is_on_floor(), _standing_on_group(player, "solid_terrain")])
		_check(false, "%s detour starts on its real room floor" % branch_id)
		return false
	if not await _walk_to(player, points[0], branch_id + " entrance"):
		return false
	var cue_indices := {}
	if jump_at is Array:
		for cue in jump_at:
			if cue is Vector2:
				var nearest_index := _nearest_index(points, cue)
				if points[nearest_index].distance_to(cue) <= 2.0:
					cue_indices[nearest_index] = true
	for index in range(points.size() - 1):
		var destination: Vector2 = points[index + 1]
		if cue_indices.has(index):
			if not await _double_jump_gap(player, destination, branch_id + " marked jump"):
				return false
		else:
			if not await _walk_to(player, destination, branch_id + " waypoint"):
				return false
	return true


func _walk_to(player: CharacterBody2D, target: Vector2, tag: String) -> bool:
	var direction: StringName = &"move_right" if target.x >= player.global_position.x else &"move_left"
	Input.action_press(direction)
	var reached := false
	var released := false
	for frame in MAX_WAYPOINT_FRAMES:
		await physics_frame
		await process_frame
		if not released and absf(player.global_position.x - target.x) <= 32.0:
			Input.action_release(direction)
			released = true
		if player.is_on_floor() and player.global_position.distance_to(target) <= 88.0:
			reached = true
			break
		if player.global_position.y > 3150.0:
			break
	Input.action_release(direction)
	await _settle(2)
	if not reached:
		printerr("FAIL: %s missed %s; pos=%s floor=%s" % [tag, target, player.global_position, player.is_on_floor()])
		failures += 1
	return reached


func _double_jump_gap(player: CharacterBody2D, target: Vector2, tag: String) -> bool:
	if not player.is_on_floor():
		_check(false, "%s double jump starts grounded" % tag)
		return false
	var direction: StringName = &"move_right" if target.x >= player.global_position.x else &"move_left"
	var takeoff := player.global_position
	Input.action_press(direction)
	Input.action_press(&"jump")
	await _settle(2)
	Input.action_release(&"jump")
	await _settle(18)
	if player.is_on_floor():
		Input.action_release(direction)
		_check(false, "%s leaves the ground after its first jump" % tag)
		return false
	Input.action_press(&"jump")
	await _settle(2)
	Input.action_release(&"jump")
	var released := false
	var landed := false
	for frame in 150:
		await physics_frame
		await process_frame
		if not released and absf(player.global_position.x - target.x) <= 42.0:
			Input.action_release(direction)
			released = true
		if player.is_on_floor() and player.global_position.distance_to(target) <= 110.0:
			landed = true
			break
	Input.action_release(direction)
	if not landed:
		printerr("FAIL: %s landing diagnostic takeoff=%s target=%s position=%s floor=%s jumps_used=%s" % [tag, takeoff, target, player.global_position, player.is_on_floor(), player.get("jumps_used")])
	_check(landed and int(player.get("jumps_used")) == 0,
		"%s uses both jumps and lands at its destination" % tag)
	return landed


func _find_corridor(corridors: Array, corridor_id: String) -> Dictionary:
	for corridor in corridors:
		if corridor is Dictionary and String(corridor.get("id", "")) == corridor_id:
			return corridor
	return {}


func _closest_floor_point(room: Dictionary, target: Vector2, player: CharacterBody2D) -> Vector2:
	var points: PackedVector2Array = room.get("floor_points", PackedVector2Array())
	var nearest := Vector2(INF, INF)
	var distance := INF
	for index in range(points.size() - 1):
		var segment_start: Vector2 = points[index]
		var segment_end: Vector2 = points[index + 1]
		var projected := Geometry2D.get_closest_point_to_segment(target, segment_start, segment_end)
		for offset in [Vector2.ZERO, Vector2(-18.0, 0.0), Vector2(18.0, 0.0),
				Vector2(-36.0, 0.0), Vector2(36.0, 0.0)]:
			var candidate: Vector2 = projected + offset
			var query := PhysicsRayQueryParameters2D.create(
				candidate + Vector2(0.0, -42.0), candidate + Vector2(0.0, 68.0))
			query.exclude = [player.get_rid()]
			var hit: Dictionary = player.get_world_2d().direct_space_state.intersect_ray(query)
			if hit.is_empty() or not hit.collider is Node \
					or not hit.collider.is_in_group("solid_terrain") \
					or Vector2(hit.normal).dot(Vector2.UP) < 0.65:
				continue
			var grounded := Vector2(candidate.x, float(hit.position.y) - 2.0)
			var candidate_distance := grounded.distance_to(target)
			if candidate_distance < distance:
				nearest = grounded
				distance = candidate_distance
	return nearest


func _nearest_index(points: PackedVector2Array, target: Vector2) -> int:
	var index := 0
	var best_distance := INF
	for candidate in points.size():
		var distance := points[candidate].distance_to(target)
		if distance < best_distance:
			index = candidate
			best_distance = distance
	return index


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
		print("PASS: all six named loop detours use real input")
		quit(0)
	else:
		printerr("FAIL: %d branch traversal check(s) failed" % failures)
		quit(1)
