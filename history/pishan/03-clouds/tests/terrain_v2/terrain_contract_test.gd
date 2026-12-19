extends SceneTree
const SCENE = preload("res://maps/painted_map.tscn")
const PROFILE = preload("res://assets/map/terrain_v2/terrain_profile.tres")
const RIDGE_STEP_IDS := [
	"repair_ridge_step_01",
	"repair_ridge_step_02",
	"repair_ridge_step_03",
	"repair_ridge_step_04",
]
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var map = SCENE.instantiate()
	root.add_child(map)
	for frame in 15:
		await physics_frame
		await process_frame
	_check(map.terrain_v2_active, "the shared scene selects and activates terrain v2")
	_check(map.player.is_on_floor(), "fresh spawn is grounded without coordinate setup")
	_check(map.collision_source_sha256 == PROFILE.source_sha256, "baked geometry is bound to the exact current collision source")
	_check(PROFILE.statistics.original_fragments == 1392, "profile was generated from all current original rock fragments")
	_check(PROFILE.statistics.rounded_outlines >= 100, "at least 100 rock contours have inward rounded corners")
	_check(PROFILE.statistics.rock_polygons < PROFILE.statistics.original_fragments, "source slab seams are merged before rounding")
	var rock_shapes := 0
	# The original route has 74 landings and 73 flights with contiguous IDs.
	var missing_original := {}
	for index in 74:
		missing_original["repair_landing_%03d" % index] = true
	for index in range(1, 74):
		missing_original["repair_flight_%03d" % index] = true
	var missing_ridge := RIDGE_STEP_IDS.duplicate()
	var unexpected_roads: Array[String] = []
	var road_shapes := 0
	var invalid := 0
	var mismatched := 0
	var lost_contacts := 0
	var outside := 0
	for solid in map.map_data.solids:
		var id := String(solid.id)
		var body: StaticBody2D = map.bodies[id]
		if id.begins_with("repair_"):
			road_shapes += 1
			if not missing_original.erase(id):
				if id in missing_ridge:
					missing_ridge.erase(id)
				else:
					unexpected_roads.append(id)
			var contact := body.get_child(0) as CollisionPolygon2D
			if body.get_child_count() != 1 or contact == null or not contact.one_way_collision:
				lost_contacts += 1
			elif contact.polygon != map._world_polygon(solid.polygon):
				lost_contacts += 1
			var rim := map.get_node("RoadRim_" + id) as Line2D
			var expected := PackedVector2Array()
			for p in solid.surface:
				expected.append(map.pixel_to_world(p))
			if rim.points != expected or body.get_meta("platform_points") != expected:
				lost_contacts += 1
			if bool(body.get_meta("wall_climbable", true)) or not body.get_meta("drop_through", false):
				lost_contacts += 1
			continue
		var source_polys: Array[PackedVector2Array] = []
		for source_poly in solid.get("collision_polygons", [solid.polygon]):
			source_polys.append(map._world_polygon(source_poly))
		# Old slabs and preserved top strips overlap. Unite their reference set
		# before subtraction: iterating a difference with overlapping fragments
		# can reintroduce a returned hole as positive fill on the next iteration.
		var reference: Array[PackedVector2Array] = []
		for source_poly in source_polys:
			var current := source_poly
			var candidate_index := 0
			while candidate_index < reference.size():
				var union := Geometry2D.merge_polygons(current, reference[candidate_index])
				if union.size() == 1 and not Geometry2D.is_polygon_clockwise(union[0]):
					current = union[0]
					reference.remove_at(candidate_index)
					candidate_index = 0
				else:
					candidate_index += 1
			reference.append(current)
		source_polys = reference
		for i in body.get_child_count():
			var collision := body.get_child(i) as CollisionPolygon2D
			if collision == null or collision.disabled:
				continue
			rock_shapes += 1
			var poly := collision.polygon
			if poly.size() < 3 or Geometry2D.triangulate_polygon(poly).is_empty():
				invalid += 1
			var visual := map.get_node_or_null("TerrainSkin_%s_%d" % [id, i]) as Polygon2D
			if visual == null or visual.polygon != poly or visual.texture == null:
				mismatched += 1
			# Difference against the exact original set proves no rock was put
			# back into the previously cleared route corridors or hollow areas.
			var remaining: Array[PackedVector2Array] = [poly]
			for old_poly in source_polys:
				var next: Array[PackedVector2Array] = []
				for piece in remaining:
					if Geometry2D.intersect_polygons(piece, old_poly).is_empty():
						next.append(piece)
					else:
						next.append_array(Geometry2D.clip_polygons(piece, old_poly))
				remaining = next
			var excess := 0.0
			for piece in remaining:
				excess += absf(_area(piece))
			if excess > 0.5:
				outside += 1
				printerr("GEOMETRY_EXCESS id=%s polygon=%d area=%.6f" % [id, i, excess])
	_check(invalid == 0, "every replacement rock polygon can be triangulated")
	_check(mismatched == 0, "every active closed-state rock collider exactly equals its textured skin")
	_check(missing_original.is_empty(), "all 147 original landing and flight IDs are present (missing: %s)" % [missing_original.keys()])
	_check(missing_ridge.is_empty(), "all four named Sunstone steps are present (missing: %s)" % [missing_ridge])
	_check(unexpected_roads.is_empty(), "no extra or duplicate repair roads (unexpected: %s)" % [unexpected_roads])
	_check(lost_contacts == 0, "all repair roads retain exact input surfaces, thin one-way collision and drop-through ownership")
	_check(outside == 0, "rounded solid rock stays within the old cleared geometry (0.5 world-square-unit boolean tolerance)")
	print("TERRAIN_METRICS rock_shapes=%d road_shapes=%d build_ms=%.3f" % [rock_shapes, road_shapes, float(map.terrain_v2_build_usec) / 1000.0])
	var fallback = load("res://maps/terrain_v2/terrain_map.gd").new()
	fallback.map_data = map.map_data.duplicate(true)
	fallback.map_scale = map.map_scale
	fallback.collision_source_sha256 = "test-stale-profile"
	print("EXPECTED_STALE_WARNING_BEGIN")
	fallback._build_world()
	print("EXPECTED_STALE_WARNING_END")
	_check(not fallback.terrain_v2_active and fallback.bodies.size() == map.bodies.size(), "a mismatched source selects a complete original-geometry fallback")
	var fallback_skin := fallback.get_node("TerrainSkin_west_summit_0") as Polygon2D
	var fallback_collision := fallback.bodies.west_summit.get_child(0) as CollisionPolygon2D
	_check(fallback_skin.polygon == fallback_collision.polygon and fallback.has_node("StoneSkin_repair_flight_001"), "stale fallback restores original solid skins and road meshes together")
	fallback.free()
	_check_ridge_steps(map, "closed fissure")
	map.central_split.set_open(true)
	map._refresh_split_geometry()
	await process_frame
	await physics_frame
	_check_ridge_steps(map, "open fissure")
	map.central_split.set_open(false)
	map._refresh_split_geometry()
	await process_frame
	await physics_frame
	_check_ridge_steps(map, "resealed fissure")
	map.queue_free()
	await process_frame
	print("TERRAIN_CONTRACT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _check_ridge_steps(map: Node2D, state: String) -> void:
	for id in RIDGE_STEP_IDS:
		var body: StaticBody2D = map.bodies.get(id)
		var contact: CollisionPolygon2D = null
		if body != null and body.get_child_count() == 1:
			contact = body.get_child(0) as CollisionPolygon2D
		_check(contact != null and not contact.disabled and contact.one_way_collision
			and body.collision_layer != 0 and body.get_meta("platform_id", "") == id
			and body.get_meta("region", "") == "mountain" and body.get_meta("one_way", false)
			and body.get_meta("drop_through", false) and not body.get_meta("wall_climbable", true),
			"%s is an active mountain one-way drop-through platform with %s" % [id, state])

func _area(poly: PackedVector2Array) -> float:
	var area := 0.0
	if poly.is_empty():
		return area
	var origin := poly[0]
	for i in poly.size():
		area += (poly[i] - origin).cross(poly[(i + 1) % poly.size()] - origin)
	return area * 0.5

func _check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS " + message)
	else:
		failures += 1
		printerr("FAIL " + message)
