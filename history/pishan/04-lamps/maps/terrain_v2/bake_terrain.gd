extends SceneTree
## Offline preparation: no geometry booleans or curve allocations during play.
const PROFILE = preload("res://maps/terrain_v2/terrain_profile.gd")
const SOURCE := "res://data/painted_collision.json"
const OUTPUT := "res://assets/map/terrain_v2/terrain_profile.tres"
var smoothed := 0
var merged_count := 0
var road_count := 0
var fallback_count := 0

func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SOURCE))
	var scale_value := float(data.scale)
	var profile := PROFILE.new()
	profile.source_sha256 = FileAccess.get_sha256(SOURCE)
	var corridors: Array[Dictionary] = []
	for solid in data.solids:
		if not String(solid.id).begins_with("repair_"):
			continue
		var top := _points(solid.surface, scale_value)
		if top[0].x > top[-1].x:
			top.reverse()
		var mask := PackedVector2Array()
		for p in top:
			mask.append(p - Vector2(0, 100))
		for i in range(top.size() - 1, -1, -1):
			mask.append(top[i] + Vector2(0, 34))
		corridors.append({"id": String(solid.id), "region": solid.region, "polygon": mask, "top": top})
	var before := 0
	var after := 0
	for solid in data.solids:
		var id := String(solid.id)
		var polygons: Array[PackedVector2Array] = []
		if id.begins_with("repair_"):
			var top := _points(solid.surface, scale_value)
			if top[0].x > top[-1].x:
				top.reverse()
			polygons.append(_shelf(top, id))
			# Keep the space around every other walkway empty, including return
			# crossings. Only the contact face of this shelf is exempt.
			for corridor in corridors:
				if corridor.id == id or corridor.region != solid.region:
					continue
				var other: PackedVector2Array = corridor.top
				if minf(minf(top[0].distance_to(other[0]), top[0].distance_to(other[-1])), minf(top[-1].distance_to(other[0]), top[-1].distance_to(other[-1]))) <= 66.0:
					continue # Shared landing / flight seam is continuous rock.
				var mask: PackedVector2Array = corridor.polygon
				var kept: Array[PackedVector2Array] = []
				for poly in polygons:
					if Geometry2D.intersect_polygons(poly, mask).is_empty():
						kept.append(poly)
					else:
						# A cut that touches our top is a junction, not a ceiling:
						# retain the original, thin contact strip there.
						for piece in Geometry2D.clip_polygons(poly, mask):
							if not Geometry2D.is_polygon_clockwise(piece):
								kept.append(piece)
				polygons = kept
			# Exact old top is always retained; intersection aprons cannot erase
			# a shared landing or change which body owns a route waypoint.
			polygons.append(_points(solid.polygon, scale_value))
			polygons = _merge(polygons)
			road_count += 1
		else:
			for poly in solid.get("collision_polygons", [solid.polygon]):
				polygons.append(_points(poly, scale_value))
			before += polygons.size()
			polygons = _merge(polygons)
			var rounded: Array[PackedVector2Array] = []
			for poly in polygons:
				var candidate := _round_inward(poly)
				if Geometry2D.triangulate_polygon(candidate).is_empty():
					candidate = poly
				if candidate != poly:
					smoothed += 1
				# Even inward samples can have chords across a concave notch.
				# Intersect with the original simple contour to keep every edge
				# inside the old physical volume, not merely every sampled vertex.
				var clipped := Geometry2D.intersect_polygons(candidate, poly)
				var has_hole := false
				for piece in clipped:
					if Geometry2D.is_polygon_clockwise(piece):
						has_hole = true
				if has_hole or clipped.is_empty():
					rounded.append(poly)
				else:
					rounded.append_array(clipped)
			polygons = rounded
			after += polygons.size()
		# Bake convex pieces rather than leaving an unchecked runtime decomposition.
		# Near-collinear remnants from source slabs are removed first. Triangles
		# are a checked fallback for the rare contour the convex solver rejects.
		var convex: Array[PackedVector2Array] = []
		for poly in polygons:
			var clean := _clean(poly)
			if clean.size() < 3:
				continue
			var triangles := Geometry2D.triangulate_polygon(clean)
			if triangles.is_empty():
				push_error("Cannot triangulate terrain " + id)
				quit(1)
				return
			var pieces := Geometry2D.decompose_polygon_in_convex(clean)
			if pieces.is_empty():
				fallback_count += 1
				for i in range(0, triangles.size(), 3):
					convex.append(PackedVector2Array([clean[triangles[i]], clean[triangles[i + 1]], clean[triangles[i + 2]]]))
			else:
				convex.append_array(pieces)
		profile.solids[id] = convex
	profile.statistics = {"original_fragments": before, "rock_polygons": after,
		"rounded_outlines": smoothed, "merged_pairs": merged_count,
		"road_shelves": road_count, "rock_corner_radius_world": 54.0,
		"route_headroom_world": 100.0, "source_scale": scale_value, "triangulation_fallbacks": fallback_count}
	var error := ResourceSaver.save(profile, OUTPUT)
	print("TERRAIN_V2_BAKE error=%d stats=%s" % [error, profile.statistics])
	quit(0 if error == OK else 1)

func _points(values: Array, scale_value: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in values:
		result.append(Vector2(float(p[0]), float(p[1])) * scale_value)
	if Geometry2D.is_polygon_clockwise(result):
		result.reverse()
	return result

func _merge(polygons: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for polygon in polygons:
		var current := polygon
		var index := 0
		while index < result.size():
			var union := Geometry2D.merge_polygons(current, result[index])
			# Multiple contours can include holes. Never fill or discard those:
			# keep the original pieces when a union is not one simple contour.
			if union.size() == 1 and not Geometry2D.is_polygon_clockwise(union[0]):
				current = union[0]
				result.remove_at(index)
				merged_count += 1
				index = 0
			else:
				index += 1
		result.append(current)
	return result

func _round_inward(poly: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in poly.size():
		var a := poly[(i + poly.size() - 1) % poly.size()]
		var b := poly[i]
		var c := poly[(i + 1) % poly.size()]
		var incoming := b - a
		var outgoing := c - b
		# Preserve thin historical top skins and straight rock walls. Only
		# convex corners can be removed without invading the old clearance.
		if incoming.cross(outgoing) <= 0.1:
			result.append(b)
			continue
		var trim := minf(54.0, minf(incoming.length(), outgoing.length()) * 0.24)
		if trim < 5.0:
			result.append(b)
			continue
		var start := b - incoming.normalized() * trim
		var finish := b + outgoing.normalized() * trim
		for sample in 7:
			var t := float(sample) / 6.0
			result.append(start.lerp(b, t).lerp(b.lerp(finish, t), t))
	var bowed := PackedVector2Array()
	for i in result.size():
		var a := result[i]
		var b := result[(i + 1) % result.size()]
		var edge := b - a
		bowed.append(a)
		# Bow only the long underside cuts inward. Original walkable tops and
		# wall-climb faces stay at their authored location.
		if edge.x >= -90.0 or edge.length() < 120.0:
			continue
		var normal := Vector2(-edge.y, edge.x).normalized()
		var amplitude := minf(42.0, edge.length() * 0.085)
		for step in range(1, 9):
			var t := float(step) / 9.0
			var point := a.lerp(b, t) + normal * sin(t * PI) * amplitude
			if Geometry2D.is_point_in_polygon(point, poly):
				bowed.append(point)
	return bowed

func _clean(poly: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in poly:
		if result.is_empty() or point.distance_to(result[-1]) > 0.05:
			result.append(point)
	if result.size() > 2 and result[0].distance_to(result[-1]) < 0.05:
		result.remove_at(result.size() - 1)
	var changed := true
	while changed and result.size() > 3:
		changed = false
		for i in result.size():
			var a := result[(i + result.size() - 1) % result.size()]
			var b := result[i]
			var c := result[(i + 1) % result.size()]
			if absf((b - a).cross(c - b)) < 0.025:
				result.remove_at(i)
				changed = true
				break
	return result

func _shelf(top: PackedVector2Array, id: String) -> PackedVector2Array:
	var result := top.duplicate()
	var length := top[-1].x - top[0].x
	var depth := 200.0 if id.begins_with("repair_flight") else 215.0
	# A broad weathered belly replaces the identical hanging teeth. End depth
	# stays consistent so neighboring flights and landings meet without slits.
	var segments := maxi(8, ceili(length / 24.0))
	for i in range(segments, -1, -1):
		var t := float(i) / float(segments)
		var x := lerpf(top[0].x, top[-1].x, t)
		var y := _height(top, x)
		var weathering := 0.91 + 0.12 * sin(x / 260.0) + 0.05 * sin(x / 93.0)
		result.append(Vector2(x, y + depth * weathering))
	return result

func _height(top: PackedVector2Array, x: float) -> float:
	for i in range(top.size() - 1):
		if x <= top[i + 1].x + 0.01:
			return lerpf(top[i].y, top[i + 1].y, (x - top[i].x) / maxf(0.001, top[i + 1].x - top[i].x))
	return top[-1].y
