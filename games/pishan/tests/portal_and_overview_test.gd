extends SceneTree

const PORTAL_TOLERANCE := 140.0
const EXPECTED_REGION_LABELS := ["山脚", "东峰", "西峰", "中峰", "山顶", "幽冥"]

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed_scene: PackedScene = load("res://main.tscn")
	_check(packed_scene != null, "main scene loads")
	if packed_scene == null:
		quit(1)
		return
	var map: Node2D = packed_scene.instantiate()
	if map == null or map.get_script() == null:
		printerr("FAIL: main scene script failed to instantiate")
		quit(1)
		return
	root.add_child(map)
	await physics_frame
	var player: CharacterBody2D = map.get("player")
	if player == null or player.get_script() == null:
		printerr("FAIL: player script failed to instantiate")
		map.queue_free()
		quit(1)
		return
	var spawn_position := player.global_position
	var landmarks: Dictionary = map.get("landmarks")
	_check(landmarks.has("portal_a") and landmarks.has("portal_b"), "both teleport landmarks are exposed")
	if not landmarks.has("portal_a") or not landmarks.has("portal_b"):
		quit(1)
		return
	var portal_a: Vector2 = landmarks["portal_a"]
	var portal_b: Vector2 = landmarks["portal_b"]
	
	# Start within the documented interaction radius, then use the same ↑ action as a player.
	player.global_position = portal_a
	player.velocity = Vector2.ZERO
	await physics_frame
	Input.action_press(&"move_up")
	await _wait_frames(60)
	_check(player.global_position.distance_to(portal_b) < PORTAL_TOLERANCE,
		"holding ↑ activates portal A and reaches B")
	var held_position := player.global_position
	await _wait_frames(30)
	_check(player.global_position.distance_to(held_position) < 25.0,
		"holding ↑ does not retrigger or chain the teleport")
	Input.action_release(&"move_up")
	await _wait_frames(55)
	Input.action_press(&"move_up")
	await _wait_frames(4)
	_check(player.global_position.distance_to(portal_a) < PORTAL_TOLERANCE,
		"a fresh ↑ press returns from portal B to A")
	Input.action_release(&"move_up")
	await _wait_frames(12)
	_check(player.is_on_floor(), "portal A arrival settles safely onto walkable terrain")
	var mountain_checkpoint: Vector2 = map.get("checkpoint_positions")["mountain"]
	_check(mountain_checkpoint.distance_to(player.global_position) < 4.0,
		"portal A saves its actual solid arrival as mountain checkpoint")
	player.global_position = Vector2(portal_a.x, portal_a.y + 2100.0)
	player.velocity = Vector2(0.0, 900.0)
	await _wait_frames(4)
	print("SAFETY_FALL_RESULT spawn=%s current=%s region=%s" % [spawn_position, player.global_position, map.get("active_region")])
	_check(player.global_position.distance_to(mountain_checkpoint) < 20.0 and _standing_on_group(player, "solid_terrain"),
		"falling below the mountain safety floor returns to saved A arrival on solid ground")
	player.global_position = portal_a
	player.velocity = Vector2.ZERO
	await physics_frame
	await _wait_frames(55)
	_emit_action(&"move_up", true)
	await physics_frame
	_emit_action(&"move_up", false)
	await _wait_frames(2)
	_check(String(map.get("active_region")) == "underworld",
		"portal transfer switches the player to the underworld safety region")
	var underworld_entry := _route_by_id(map.get("main_route_platforms"), "underworld_entry")
	_check(not underworld_entry.is_empty(), "underworld contains its solid entry route")
	if underworld_entry.is_empty():
		quit(1)
		return
	var legal_x := 5900.0
	var legal_y := _surface_y_at_x(underworld_entry, legal_x)
	player.global_position = Vector2(legal_x, legal_y - 2.0)
	player.velocity = Vector2.ZERO
	await _wait_frames(4)
	print("UNDERWORLD_FLOOR_RESULT x=%.1f expected_y=%.1f pos=%s floor=%s solid=%s region=%s" % [legal_x, legal_y, player.global_position, player.is_on_floor(), _standing_on_group(player, "solid_terrain"), map.get("active_region")])
	_check(absf(player.global_position.x - legal_x) < 2.0
		and _standing_on_group(player, "solid_terrain"),
		"solid underworld floor does not trigger the safety reset")
	player.global_position = portal_a
	player.velocity = Vector2.ZERO
	await physics_frame

	# M shows a runtime overview derived from the current route and freezes the player.
	var overview := map.get("map_overview") as Node2D
	_check(overview != null, "map exposes its runtime overview node")
	var region_labels: Array = []
	var overview_gate_ids := {}
	if overview != null:
		var route_lines := overview.find_children("*", "Line2D", true, false)
		var routes_by_id := {}
		var main_routes: Array = map.get("main_route_platforms")
		var expected_main_ids := {}
		for platform in main_routes:
			expected_main_ids[String(platform.id)] = true
		for line in route_lines:
			if line.is_in_group("overview_routes") and line.has_meta("route_id"):
				var route_id := String(line.get_meta("route_id"))
				if expected_main_ids.has(route_id):
					routes_by_id[route_id] = line
		_check(routes_by_id.size() == main_routes.size(), "overview contains one route for every main platform")
		for platform in main_routes:
			var route_id := String(platform.id)
			_check(routes_by_id.has(route_id), "overview includes main route %s" % route_id)
			if routes_by_id.has(route_id):
				var line := routes_by_id[route_id] as Line2D
				var expected_points := PackedVector2Array()
				for point in platform.points:
					expected_points.append(map.call("_world_to_map", point))
				_check(line.points == expected_points,
					"overview route %s matches every sampled world point" % route_id)
		var portal_line := overview.get_node_or_null("PortalConnection") as Line2D
		_check(portal_line != null and portal_line.points.size() == 2,
			"overview shows the A-to-B teleport connection")
		if portal_line != null and portal_line.points.size() == 2:
			_check(portal_line.points[0].distance_to(map.call("_world_to_map", portal_a)) < 0.1
				and portal_line.points[1].distance_to(map.call("_world_to_map", portal_b)) < 0.1,
				"overview portal line matches both world landmarks")
		var labels := overview.find_children("*", "Label", true, false)
		var visible_names := ""
		for label in labels:
			visible_names += (label as Label).text
		for landmark_name in ["后羿弓", "开山斧", "母亲残魂", "山顶封印"]:
			_check(visible_names.contains(landmark_name), "overview labels %s" % landmark_name)
		for label in labels:
			if label.is_in_group("overview_regions"):
				region_labels.append((label as Label).text)
		var gate_markers := overview.find_children("*", "Node", true, false)
		for marker in gate_markers:
			if marker.is_in_group("overview_gates") and marker.has_meta("gate_id"):
				overview_gate_ids[String(marker.get_meta("gate_id"))] = true
	for region_name in EXPECTED_REGION_LABELS:
		_check(region_labels.has(region_name), "overview labels region %s" % region_name)
	_check(overview_gate_ids.has("bow_gate") and overview_gate_ids.has("axe_gate"),
		"overview marks both ability gates")

	_emit_action(&"map", true)
	await physics_frame
	_emit_action(&"map", false)
	_check(map.get("map_panel").visible, "M opens the map overview")
	var frozen_position := player.global_position
	Input.action_press(&"move_right")
	await _wait_frames(10)
	Input.action_release(&"move_right")
	_check(player.get("controls_frozen") and player.global_position.distance_to(frozen_position) < 1.0,
		"movement input cannot move the player while the overview is open")
	_emit_action(&"map", true)
	await physics_frame
	_emit_action(&"map", false)
	_check(not map.get("map_panel").visible and not player.get("controls_frozen"),
		"closing the overview restores player control")

	if failures == 0:
		print("PASS: portal round trip, held-key guard, safe arrival, runtime overview")
		quit(0)
	else:
		printerr("FAIL: %d portal/overview check(s) failed" % failures)
		quit(1)


func _wait_frames(count: int) -> void:
	for index in count:
		await physics_frame


func _emit_action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func _standing_on_platform(player: CharacterBody2D, platform_id: String) -> bool:
	if not player.is_on_floor():
		return false
	var query := PhysicsRayQueryParameters2D.create(
		player.global_position + Vector2(0.0, -3.0),
		player.global_position + Vector2(0.0, 14.0),
	)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_2d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider is StaticBody2D \
		and String(hit.collider.get_meta("platform_id", "")) == platform_id


func _standing_on_group(player: CharacterBody2D, group_name: String) -> bool:
	if not player.is_on_floor():
		return false
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is Node and collider.is_in_group(group_name):
			return true
	var query := PhysicsRayQueryParameters2D.create(
		player.global_position + Vector2(0.0, -3.0),
		player.global_position + Vector2(0.0, 14.0),
	)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_2d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider is Node and hit.collider.is_in_group(group_name)


func _route_by_id(routes: Array, route_id: String) -> Dictionary:
	for route in routes:
		if String(route.get("id", "")) == route_id:
			return route
	return {}


func _surface_y_at_x(route: Dictionary, x: float) -> float:
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	for index in range(points.size() - 1):
		var a: Vector2 = points[index]
		var b: Vector2 = points[index + 1]
		if x >= minf(a.x, b.x) and x <= maxf(a.x, b.x):
			if is_equal_approx(a.x, b.x):
				return minf(a.y, b.y)
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return INF


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)


