extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")

var failures := 0
var checks_run := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed_scene: PackedScene = MAIN_SCENE
	_check(packed_scene != null, "main scene loads")
	if packed_scene == null:
		_quit_failed("main scene is unavailable")
		return
	var map := packed_scene.instantiate() as Node2D
	_check(map != null and map.get_script() != null, "map script instantiates")
	if map == null or map.get_script() == null:
		_quit_failed("map could not be instantiated")
		return
	root.add_child(map)
	await physics_frame
	var player := map.get("player") as CharacterBody2D
	_check(player != null and player.get_script() != null, "player is available for geometry checks")
	if player == null or player.get_script() == null:
		_quit_failed("player is unavailable")
		return

	var geometry: Variant = map.get("geometry_data")
	_check(geometry is Dictionary, "world geometry data is exposed")
	if not geometry is Dictionary:
		_quit_failed("world geometry contract is missing")
		return
	var rooms: Array = geometry.get("rooms", [])
	var corridors: Array = geometry.get("corridors", [])
	var terrain: Array = geometry.get("terrain_polygons", [])
	var interior_solids: Array = geometry.get("interior_solids", [])
	var graph: Dictionary = geometry.get("room_graph", {})
	var traversal_routes: Dictionary = geometry.get("traversal_routes", {})
	_check(rooms.size() >= 40 and not corridors.is_empty() and terrain.size() >= 20,
		"map contains substantial room, corridor, and solid terrain geometry")
	_check(interior_solids.size() >= 4, "large chambers contain solid interior rock shelves")
	_check(not graph.is_empty() and not traversal_routes.is_empty(),
		"room graph and traversal routes are exposed")
	if rooms.is_empty() or corridors.is_empty() or terrain.is_empty() or graph.is_empty():
		_quit_failed("world geometry is incomplete")
		return

	var region_by_room := {}
	var invalid_polygons := 0
	var invalid_room_fields := 0
	for room in rooms:
		if not room is Dictionary:
			invalid_polygons += 1
			continue
		var room_id := String(room.get("id", ""))
		region_by_room[room_id] = String(room.get("region", ""))
		var polygon: Variant = room.get("polygon")
		if room_id.is_empty() or not polygon is PackedVector2Array or _polygon_area(polygon) < 1000.0:
			invalid_polygons += 1
		if not room.has("name") or not room.has("floor_points") or not room.has("kind") \
				or not room.has("decor_position"):
			invalid_room_fields += 1
	_check(invalid_polygons == 0, "room free-space polygons have valid IDs and nonzero area")
	_check(invalid_room_fields == 0, "all room records expose their semantic fields")

	var invalid_corridors := 0
	for corridor in corridors:
		var polygon: Variant = corridor.get("polygon") if corridor is Dictionary else null
		if not corridor is Dictionary or String(corridor.get("id", "")).is_empty() \
				or not polygon is PackedVector2Array or _polygon_area(polygon) < 1000.0:
			invalid_corridors += 1
	_check(invalid_corridors == 0, "connecting passages are represented by nonempty polygons")
	var invalid_terrain := 0
	for polygon_data in terrain:
		var polygon: Variant = polygon_data.get("polygon") if polygon_data is Dictionary else null
		if not polygon_data is Dictionary or String(polygon_data.get("id", "")).is_empty() \
				or not polygon is PackedVector2Array or _polygon_area(polygon) < 1.0:
			invalid_terrain += 1
	_check(invalid_terrain == 0, "solid terrain fragments have nonempty polygon geometry")
	var invalid_interior_solids := 0
	for interior in interior_solids:
		var polygon: Variant = interior.get("polygon") if interior is Dictionary else null
		if not interior is Dictionary or not bool(interior.get("is_interior", false)) \
				or not polygon is PackedVector2Array or _polygon_area(polygon) <= 1000.0:
			invalid_interior_solids += 1
	_check(invalid_interior_solids == 0, "vault shelves are explicit solid geometry")

	var graph_stats := _inspect_graph(graph, region_by_room)
	_check(bool(graph_stats.valid), "room graph has symmetric links with no dangling rooms")
	_check(int(graph_stats.components_by_region) == 0,
		"each mountain and underworld room is reachable within its region")
	_check(int(graph_stats.loops) > 2, "room graph contains multiple independent loops")
	_check(int(graph_stats.branches) >= 3, "room graph has multiple real branch junctions")

	var all_routes: Array = map.get("main_route_platforms") + map.get("exploration_platforms")
	_check(all_routes.size() >= 10, "main and optional route metadata remains available")
	var route_ids := {}
	var semisolid_routes := 0
	var semisolid_length := 0.0
	var invalid_routes := 0
	for route in all_routes:
		if not route is Dictionary:
			invalid_routes += 1
			continue
		var route_id := String(route.get("id", ""))
		if route_id.is_empty() or route_ids.has(route_id):
			invalid_routes += 1
		route_ids[route_id] = true
		var points: Variant = route.get("points")
		if not points is PackedVector2Array or points.size() < 2:
			invalid_routes += 1
		if not points is PackedVector2Array or points.size() < 2:
			continue
		var length := _polyline_length(points)
		var is_semisolid := bool(route.get("one_way", false)) or bool(route.get("drop_through", false))
		if is_semisolid:
			semisolid_routes += 1
			semisolid_length += length
	_check(invalid_routes == 0, "route records have unique IDs and valid points")
	_check(semisolid_routes == 2, "exactly two short optional paths allow down+jump passage")
	var solid_surface_sections := 0
	var solid_surface_length := 0.0
	for room in rooms:
		if room is Dictionary and room.get("floor_points") is PackedVector2Array:
			var floor_points: PackedVector2Array = room.floor_points
			if floor_points.size() >= 2:
				solid_surface_sections += floor_points.size() - 1
				solid_surface_length += _polyline_length(floor_points)
	var semisolid_count_ratio := float(semisolid_routes) / float(maxi(1, semisolid_routes + solid_surface_sections))
	_check(solid_surface_sections > 0 and semisolid_count_ratio < 0.05,
		"down+jump sections remain below five percent of traversable floor sections")
	_check(semisolid_length > 0.0 and semisolid_length / maxf(semisolid_length + solid_surface_length, 1.0) < 0.05,
		"down+jump paths remain below five percent by route length")
	for route_id in ["foot_base", "east_lower", "east_middle", "east_upper", "west_climb_main",
			"central_climb_main", "summit_lower", "summit_middle", "summit_upper", "underworld_entry"]:
		_check(route_ids.has(route_id), "story traversal route %s exists" % route_id)
		var traversal: Variant = traversal_routes.get(route_id)
		_check(traversal is Dictionary and traversal.get("points") is PackedVector2Array,
			"%s has a movement path for runtime traversal" % route_id)
		if traversal is Dictionary:
			var jump_at: Variant = traversal.get("jump_at", [])
			_check(jump_at is Array, "%s exposes any required jump cues as a list" % route_id)

	var terrain_collision_ids := {}
	var solid_bodies := map.get_tree().get_nodes_in_group("solid_terrain")
	var collision_nodes := map.find_children("Collision_*", "CollisionPolygon2D", true, false)
	var invalid_solid_bodies := 0
	for body in solid_bodies:
		if not body is StaticBody2D or not body.is_in_group("walkable_platforms"):
			invalid_solid_bodies += 1
	_check(not solid_bodies.is_empty() and invalid_solid_bodies == 0,
		"solid terrain uses physical, walkable static bodies")
	var invalid_solid_collisions := 0
	for collision in collision_nodes:
		if not collision is CollisionPolygon2D:
			continue
		if collision.has_meta("terrain_id"):
			var terrain_id := String(collision.get_meta("terrain_id"))
			terrain_collision_ids[terrain_id] = true
			if collision.one_way_collision or bool(collision.get_meta("one_way", true)):
				invalid_solid_collisions += 1
	_check(invalid_solid_collisions == 0, "mountain and underworld terrain collisions are solid")
	_check(terrain_collision_ids.size() == terrain.size(),
		"every terrain polygon has one physical collision counterpart")
	var missing_terrain_collisions := 0
	for polygon_data in terrain:
		if polygon_data is Dictionary:
			if not terrain_collision_ids.has(String(polygon_data.get("id", ""))):
				missing_terrain_collisions += 1
	_check(missing_terrain_collisions == 0, "every terrain fragment has its matching collision ID")

	var one_way_collisions := 0
	for collision in collision_nodes:
		if collision is CollisionPolygon2D and collision.one_way_collision:
			one_way_collisions += 1
	_check(not collision_nodes.is_empty()
		and float(one_way_collisions) / float(collision_nodes.size()) < 0.05,
		"one-way collision pieces remain below five percent of all world collision pieces")

	var overview := map.get("map_overview") as Node2D
	_check(overview != null, "overview node is present")
	if overview != null:
		_check(_overview_areas_match(overview, terrain, "overview_terrain"),
			"overview displays the filled solid terrain polygons")
		_check(_overview_areas_match(overview, interior_solids, "overview_interior"),
			"overview displays the interior rock shelves above chamber space")
		_check(_overview_areas_match(overview, corridors, "overview_corridors"),
			"overview displays filled connecting corridors")
		_check(_overview_areas_match(overview, rooms, "overview_rooms"),
			"overview displays filled chambers and terraces")
		var hidden_route_lines := true
		for line in overview.get_tree().get_nodes_in_group("overview_routes"):
			if line is Line2D and String(line.get_meta("route_id", "")) != "portal_connection":
				hidden_route_lines = hidden_route_lines and not line.visible
		_check(hidden_route_lines, "route centerlines are hidden behind the filled overview geometry")

	var landmarks: Dictionary = map.get("landmarks")
	for landmark in ["mother_foot", "bow", "forge", "mother_middle", "soul", "summit", "portal_a", "portal_b"]:
		_check(landmarks.has(landmark), "story landmark %s is registered" % landmark)
	for portal_id in ["portal_a", "portal_b"]:
		_check(landmarks.has(portal_id) and landmarks[portal_id] is Vector2,
			"%s has a physical interaction location" % portal_id)

	map.queue_free()
	await physics_frame
	print("LAYOUT_COUNTS rooms=%d corridors=%d terrain_polygons=%d interior_solids=%d floor_segments=%d traversal_routes=%d graph_loops=%d graph_branches=%d semisolid_routes=%d checks=%d failures=%d" % [rooms.size(), corridors.size(), terrain.size(), interior_solids.size(), solid_surface_sections, traversal_routes.size(), graph_stats.loops, graph_stats.branches, semisolid_routes, checks_run, failures])
	if failures == 0:
		print("PASS: world layout contract and aggregated geometry thresholds")
		quit(0)
	else:
		printerr("FAIL: %d world geometry check(s) failed" % failures)
		quit(1)


func _inspect_graph(graph: Dictionary, region_by_room: Dictionary) -> Dictionary:
	var valid := true
	var edges := {}
	var adjacency_by_region := {}
	var branch_count := 0
	for room_id_variant in graph:
		var room_id := String(room_id_variant)
		var neighbours: Variant = graph[room_id_variant]
		if not neighbours is Array or not region_by_room.has(room_id):
			valid = false
			continue
		if neighbours.size() >= 3:
			branch_count += 1
		var region := String(region_by_room[room_id])
		if not adjacency_by_region.has(region):
			adjacency_by_region[region] = {}
		adjacency_by_region[region][room_id] = []
		for neighbour_variant in neighbours:
			var neighbour := String(neighbour_variant)
			if not graph.has(neighbour_variant) or not region_by_room.has(neighbour):
				valid = false
				continue
			if not graph[neighbour_variant].has(room_id_variant):
				valid = false
			if String(region_by_room[neighbour]) != region:
				valid = false
			adjacency_by_region[region][room_id].append(neighbour)
			var edge_key := "%s|%s" % ([room_id, neighbour] if room_id < neighbour else [neighbour, room_id])
			edges[edge_key] = true
	var components_by_region := 0
	# Each region must form exactly one connected component; underworld is portal-connected at runtime.
	var region_components: Dictionary = {}
	for region in adjacency_by_region:
		region_components[region] = _component_count(adjacency_by_region[region])
		if int(region_components[region]) != 1:
			components_by_region += 1
	var vertices := graph.size()
	var components := 0
	for region in region_components:
		components += int(region_components[region])
	var loops := edges.size() - vertices + components
	return {"valid": valid, "loops": loops, "branches": branch_count,
		"components_by_region": components_by_region}


func _component_count(adjacency: Dictionary) -> int:
	var unseen := adjacency.duplicate()
	var count := 0
	while not unseen.is_empty():
		count += 1
		var queue: Array = [unseen.keys()[0]]
		unseen.erase(queue[0])
		while not queue.is_empty():
			var current: String = queue.pop_front()
			for neighbour in adjacency[current]:
				if unseen.has(neighbour):
					unseen.erase(neighbour)
					queue.append(neighbour)
	return count


func _overview_areas_match(overview: Node2D, data: Array, group_name: String) -> bool:
	var shapes: Dictionary = {}
	for shape in overview.get_tree().get_nodes_in_group(group_name):
		if shape is Polygon2D and shape.has_meta("source_id"):
			shapes[String(shape.get_meta("source_id"))] = shape
	if shapes.size() != data.size():
		return false
	for item in data:
		if not item is Dictionary:
			return false
		var source_id := String(item.get("id", ""))
		if not shapes.has(source_id):
			return false
		var shape := shapes[source_id] as Polygon2D
		var expected: Variant = item.get("polygon")
		if not expected is PackedVector2Array or shape.get_meta("world_polygon") != expected:
			return false
	return true


func _polygon_area(points: PackedVector2Array) -> float:
	if points.size() < 3:
		return 0.0
	var doubled_area := 0.0
	for index in points.size():
		doubled_area += points[index].cross(points[(index + 1) % points.size()])
	return absf(doubled_area) * 0.5


func _polyline_length(points: PackedVector2Array) -> float:
	var length := 0.0
	for index in range(points.size() - 1):
		length += points[index].distance_to(points[index + 1])
	return length


func _quit_failed(reason: String) -> void:
	printerr("FAIL: " + reason)
	quit(1)


func _check(condition: bool, message: String) -> void:
	checks_run += 1
	if condition:
		return
	else:
		failures += 1
		printerr("FAIL: " + message)
