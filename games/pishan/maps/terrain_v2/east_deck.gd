extends RefCounted
## East footbridge. The existing RoadRim, StoneSkin and one-way body keep
## their authored contacts. The painted planks sit behind the player.
const BOARDS := preload("res://maps/trail_sample/trailcraft_0.png")
const RIMS := preload("res://maps/terrain_v2/moon_ledge.gd")
const DECK := "repair_flight_017"
# Source row, height relative to the footfall, and moonlight tint.
# Reuse the lower timber as a second, shaded beam behind the tie ropes.
const ROWS := [
	[66, -52, Color("b9cbe6")], [246, 0, Color("e6edfa")], [296, 24, Color("b3bfd2")],
	[272, 24, Color("8f9fb7")], [298, 46, Color("72829a")], [392, 72, Color("a5b3c9")]
]

static func setup(map: Node2D, host: Node2D, edges: Dictionary) -> void:
	var bodies: Dictionary = map.get("bodies")
	for id in [DECK, "repair_flight_016", "repair_landing_016", "repair_landing_017", "repair_flight_018"]:
		if not bodies.has(id) or not bodies[id].has_meta("platform_points"):
			return
	var west: PackedVector2Array = bodies.repair_flight_016.get_meta("platform_points").duplicate()
	var line: PackedVector2Array = bodies[DECK].get_meta("platform_points")
	var left: PackedVector2Array = bodies.repair_landing_016.get_meta("platform_points")
	var right: PackedVector2Array = bodies.repair_landing_017.get_meta("platform_points")
	var slope: PackedVector2Array = bodies.repair_flight_018.get_meta("platform_points")
	for segment in [west, left, line, right, slope]:
		if segment.size() < 2 or segment[0].x >= segment[-1].x:
			return
	if west[-1] != left[0] or left[-1] != line[0] or line[-1] != right[0] or right[-1] != slope[0]:
		return
	var art := Node2D.new()
	art.name = "EastDeck"
	art.z_index = 1
	host.add_child(art)
	# The caller owns the rock brushes. Resolve them after its script has loaded.
	var banks = load("res://maps/terrain_v2/crag_banks.gd")
	west.append_array(left.slice(1))
	var east := right.duplicate()
	east.append_array(slope.slice(1))
	# The exposed lower faces follow the trimmed solids beneath each end.
	for id: String in ["east_foot_west", "central_east_lower"]:
		var wall := _face(edges, id)
		if wall.size() < 2:
			continue
		banks._strip(art, id, wall, 2, 156.0)
		RIMS.trail(art, wall, "Recess_" + id, RIMS.GREEN, 48.0, Color("70839a"))
		art.get_child(-1).z_index = -1
		var is_east := id == "east_foot_west"
		var end := wall[0] if is_east else wall[-1]
		var facing := 1 if is_east else -1
		var offset := Vector2(46, 32) if is_east else Vector2(-48, -2)
		banks._hang(art, id, end + offset, Vector2(156, 181), not is_east)
		banks._cap(art, id, end, facing, 0.181)
		var cap := art.get_child(-1) as Polygon2D
		cap.modulate = Color("8091a9")
		cap.z_index = -1
		if is_east:
			banks._hang(art, "Bank", wall[-1] + Vector2(-56, -44), Vector2(218, 226), true)
	banks._strip(art, "WestApproach", west, 0, 178.0)
	banks._strip(art, "EastApproach", east, 1, 234.0)
	banks._hang(art, "WestDeckPier", left[-1] + Vector2(-25, 27), Vector2(145, 159), true)
	banks._cap(art, "EastDeckWest", left[-1], -1, 0.222)
	banks._cap(art, "EastDeckEast", right[0], 1, 0.234)
	banks._hang(art, "EastDeckPier", right[0] + Vector2(53, 31), Vector2(205, 204), false)
	_planks(art, line)

static func _face(edges: Dictionary, id: String) -> PackedVector2Array:
	var heights := {}
	for edge: Vector4 in edges:
		if edges[edge] != id or edge.z <= edge.x:
			continue
		if absf(edge.y - edge.w) > edge.z - edge.x:
			continue
		heights[edge.x] = minf(heights.get(edge.x, INF), edge.y)
		heights[edge.z] = minf(heights.get(edge.z, INF), edge.w)
	var xs := heights.keys()
	xs.sort()
	var wall := PackedVector2Array()
	for x: float in xs:
		wall.append(Vector2(x, heights[x]))
	return wall

static func _planks(parent: Node2D, line: PackedVector2Array) -> void:
	# Row 246 is the centre of the painted tread. Join the three lengths
	# through the centre of each end post, keeping the uprights vertical.
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	var tints := PackedColorArray()
	var pieces: Array[PackedInt32Array] = []
	var span := (line[-1].x - line[0].x) / 3.0
	for section in 3:
		var lo := line[0].x + span * section
		var hi := lo + span
		var a := 54.0 if section == 0 else 104.0
		var b := 1482.0 if section == 2 else 1434.0
		var first := vertices.size()
		for i in range(1, line.size()):
			var p := line[i - 1]
			var q := line[i]
			if q.x <= lo or p.x >= hi:
				continue
			var cols := [minf(q.x, hi)]
			if vertices.size() == first:
				cols.push_front(lo)
			for x: float in cols:
				var u := lerpf(a, b, (x - lo) / span)
				var y := remap(x, p.x, q.x, p.y, q.y)
				for j in ROWS.size():
					var row: Array = ROWS[j]
					var k := vertices.size()
					var prev := k - ROWS.size()
					# Duplicate the beam seam at height 24 to restart its UVs.
					if prev >= first and j != 0 and j != 3:
						pieces.append(PackedInt32Array([prev - 1, prev, k, k - 1]))
					vertices.append(Vector2(x, y + row[1]))
					uv.append(Vector2(u, row[0]))
					tints.append(row[2])
	var wood := Polygon2D.new()
	wood.name = "EastPlanks"
	wood.texture = BOARDS
	wood.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	wood.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	wood.polygon = vertices
	wood.uv = uv
	wood.vertex_colors = tints
	wood.polygons = pieces
	parent.add_child(wood)
