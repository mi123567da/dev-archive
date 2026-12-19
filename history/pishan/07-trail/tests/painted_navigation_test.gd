extends SceneTree
const SCENE := preload("res://maps/painted_map.tscn")
const NAVIGATION := preload("res://maps/painted_navigation.gd")
const COLLISION_PATH := "res://data/painted_collision.json"
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var collision_hash_before := _file_sha(COLLISION_PATH)
	var map := SCENE.instantiate()
	root.add_child(map)
	await physics_frame
	await process_frame
	var collision_hash_after := _file_sha(COLLISION_PATH)
	_check(collision_hash_before == collision_hash_after and map.collision_source_sha256 == collision_hash_after, "loading navigation and artwork leaves the current collision source byte-identical")
	var phases := [
		[false,false,false,false,"mountain","bow"],
		[true,false,false,false,"mountain","forge"],
		[true,true,false,false,"mountain","upper_portal"],
		[true,true,false,false,"underworld","soul"],
		[true,true,true,false,"underworld","underworld_portal"],
		[true,true,true,false,"mountain","summit"],
		[false,false,false,false,"underworld","underworld_portal"],
		[true,false,false,false,"underworld","underworld_portal"],
		[true,true,true,true,"mountain",""],
		[true,true,true,true,"underworld",""]
	]
	for phase in phases:
		map.has_bow = phase[0]
		map.has_axe = phase[1]
		map.has_soul = phase[2]
		map.won = phase[3]
		# Completed exploration includes the physical split; sealed legacy wins
		# retain summit guidance and are covered by stage6_guidance_test.gd.
		map.central_split.set_open(map.won)
		map.active_region = phase[4]
		var origin := "spawn" if map.active_region == "mountain" else "underworld_portal"
		map.player.global_position = map.landmark_position(origin)
		map.set_map_open(true)
		var destination: String = map.current_destination()
		_check(destination == phase[5], "story phase selects the next reachable destination: %s" % [phase])
		var path: PackedVector2Array = map.overview_route.points
		if destination.is_empty():
			_check(path.is_empty(), "completion clears the task route")
		else:
			_check(not path.is_empty() and path[-1].distance_to(map.landmark_position(destination)) < 0.01, "guide reaches the selected landmark without crossing regions")
			_check(_follows_authored_edges(path, map.navigation), "guide uses authored roads rather than straight shortcuts")
		map.set_map_open(false)
	# Return guidance must work from the far end, not only from the portal.
	for pair in [["bow","forge","mountain"],["forge","upper_portal","mountain"],["soul","underworld_portal","underworld"],["upper_portal","summit","mountain"]]:
		var path: PackedVector2Array = map.navigation.path_from(map.landmark_position(pair[0]),pair[2],map.map_data.landmarks[pair[1]].surface_id)
		_check(not path.is_empty() and path[-1].distance_to(map.landmark_position(pair[1])) < 0.01 and _follows_authored_edges(path,map.navigation), "return guide connects %s to %s" % [pair[0],pair[1]])
	# Start halfway along a flight: projection must retain the current segment.
	var edge: Array = map.navigation.edges[0]
	var a: Vector2 = map.navigation.vertices[edge[0]].position
	var b: Vector2 = map.navigation.vertices[edge[1]].position
	var halfway := (a+b)*0.5
	var mid_path: PackedVector2Array = map.navigation.path_from(halfway,"mountain",map.map_data.landmarks.bow.surface_id)
	_check(not mid_path.is_empty() and mid_path[0].distance_to(halfway) < 0.01 and _follows_authored_edges(mid_path,map.navigation), "mid-flight guide starts on the current road")
	var wrong_region: PackedVector2Array = map.navigation.path_from(map.landmark_position("spawn"),"mountain",map.map_data.landmarks.soul.surface_id)
	_check(wrong_region.is_empty(), "guide never draws a direct line through the mountain to the underworld")
	var fixture := {"main_route":[
		{"region":"mountain","waypoints":[{"surface_id":"a","pos":[-10,0]},{"surface_id":"b","pos":[10,0]}]},
		{"region":"mountain","waypoints":[{"surface_id":"c","pos":[0,-10]},{"surface_id":"d","pos":[0,10]}]}
	]}
	var crossing := NAVIGATION.new(fixture,1.0)
	_check(crossing.path_from(Vector2(-10,0),"mountain","d").is_empty(), "crossing roads do not become a fictional junction")
	map.has_bow = true
	map.has_axe = false
	map.has_soul = false
	map.won = false
	map.active_region = "mountain"
	map.set_map_open(true)
	_check(map.overview_markers.bow.color == Color("87d6b1") and map.overview_markers.forge.scale.x > 1.0, "overview distinguishes collected items and the next target")
	_check(map.player.controls_frozen and not map.progress.visible, "route overview keeps the player paused and HUD hidden")
	map.set_map_open(false)
	_check(not map.player.controls_frozen and map.progress.visible, "closing the route overview restores play and HUD")
	var road_supports := 0
	var valid_road_skins := 0
	for solid in map.map_data.get("solids", []):
		var solid_id := String(solid.id)
		if not solid_id.begins_with("repair_"):
			continue
		var surface: PackedVector2Array = map.bodies[solid_id].get_meta("platform_points", PackedVector2Array())
		if surface.size() < 2:
			continue
		road_supports += 1
		var skin := map.get_node_or_null("StoneSkin_" + solid_id) as Polygon2D
		if skin != null and _road_skin_matches_surface(skin, surface, solid_id):
			valid_road_skins += 1
	_check(road_supports > 0 and valid_road_skins == road_supports, "every repair support has a textured mesh with surface-aligned vertices and matching UV rows (%d/%d)" % [valid_road_skins, road_supports])
	print("Navigation checks: %d; failures: %d" % [checks,failures])
	map.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _follows_authored_edges(path: PackedVector2Array, navigation: RefCounted) -> bool:
	for index in range(1,path.size()):
		var covered := false
		for edge in navigation.edges:
			var a: Vector2 = navigation.vertices[edge[0]].position
			var b: Vector2 = navigation.vertices[edge[1]].position
			if Geometry2D.get_closest_point_to_segment(path[index-1],a,b).distance_to(path[index-1]) < 0.01 and Geometry2D.get_closest_point_to_segment(path[index],a,b).distance_to(path[index]) < 0.01:
				covered = true
				break
		if not covered:
			return false
	return true

func _check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + description)

func _road_skin_matches_surface(skin: Polygon2D, source_surface: PackedVector2Array, solid_id: String) -> bool:
	if skin.texture == null:
		return false
	var surface := source_surface.duplicate()
	if surface[0].x > surface[-1].x:
		surface.reverse()
	var point_count := surface.size()
	if skin.polygon.size() != point_count * 2 or skin.uv.size() != skin.polygon.size():
		return false
	var depth := 54.0 if solid_id.begins_with("repair_landing") else 72.0
	var texture_height := float(skin.texture.get_height())
	var pixel_scale := depth / (texture_height - 28.0)
	var top_overhang := 28.0 * pixel_scale
	var distances: Array[float] = [surface[0].x]
	for index in range(1, point_count):
		distances.append(distances[-1] + surface[index - 1].distance_to(surface[index]))
	for index in range(point_count):
		var top_point := surface[index] - Vector2(0, top_overhang)
		var top_uv := Vector2(distances[index] / pixel_scale, 0)
		var bottom_index := point_count + point_count - 1 - index
		var bottom_point := surface[index] + Vector2(0, depth)
		var bottom_uv := Vector2(distances[index] / pixel_scale, texture_height)
		# Texture row 28, just below the decorative grass lip, maps onto the collision top.
		if skin.polygon[index].distance_to(top_point) > 0.02 or (skin.polygon[index] + Vector2(0, top_overhang)).distance_to(surface[index]) > 0.02:
			return false
		if skin.uv[index].distance_to(top_uv) > 0.02:
			return false
		if skin.polygon[bottom_index].distance_to(bottom_point) > 0.02 or skin.uv[bottom_index].distance_to(bottom_uv) > 0.02:
			return false
	return true

func _file_sha(path: String) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(FileAccess.get_file_as_bytes(path))
	return hashing.finish().hex_encode()
