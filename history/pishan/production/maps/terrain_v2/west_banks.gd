extends RefCounted

const RIMS := preload("res://maps/terrain_v2/moon_ledge.gd")
# Restrict each solid to the exposed part of its baked upper contour.
# The west_forge contact ends at x=810, before the lip of the one-way road.
const WINDOWS := {
	"west_forge": Rect2(455, 2689, 357, 14),
	"west_low_torii": Rect2(1450, 3500, 349, 23),
	"west_foot_platform": Rect2(2812, 3575, 235, 15),
}

static func setup(map: Node2D, host: Node2D, edges: Dictionary) -> void:
	if not map.bodies.has("west_forge"): return
	# Resolve the caller from the resource cache after both scripts have loaded.
	var banks = load("res://maps/terrain_v2/crag_banks.gd")
	var samples := {}
	for edge: Vector4 in edges:
		var id: String = edges[edge]
		if not WINDOWS.has(id) or edge.x >= edge.z or absf(edge.y - edge.w) > 1.3 * (edge.z - edge.x): continue
		var window: Rect2 = WINDOWS[id]
		if window.has_point(Vector2(edge.x, edge.y)) and window.has_point(Vector2(edge.z, edge.w)):
			if not samples.has(id): samples[id] = {}
			samples[id][edge.x] = edge.y
			samples[id][edge.z] = edge.w
	for id: String in samples:
		var keys: Array = samples[id].keys()
		keys.sort()
		var path := PackedVector2Array()
		for x in keys:
			path.append(Vector2(x, samples[id][x]))
		var label := "WestBank_" + id
		var low := id == "west_foot_platform"
		# The small lower shelf recedes behind the main road as it turns.
		banks._strip(host, label, path, 1 if id == "west_low_torii" else 0, 94.0 if low else 113.0)
		var layer := _layer(host, "RecessedShelf", -1) if low else host
		RIMS.trail(layer, path, label, RIMS.GREEN, 35.0 if low else 50.0, Color("899ebb") if low else Color("cedce9"))
		banks._cap(host, label + "_L", path[0], 1, .17)
		if not low:
			banks._cap(host, label + "_R", path[-1], -1, .15)
	if samples.has("west_forge"):
		banks._hang(host, "WestBank_Notch", Vector2(758, 2709), Vector2(118, 133), false)
		banks._hang(host, "WestBank_Cleft", Vector2(806, 2762), Vector2(121, 145), true)
		var landing = map.bodies.get("repair_landing_036")
		if landing and landing.has_meta("platform_points"):
			var lip: PackedVector2Array = landing.get_meta("platform_points")
			if lip.size() >= 2:
				var foot := lip[0] if lip[0].x < lip[-1].x else lip[-1]
				var face := _layer(host, "EntryFace", 1)
				banks._hang(face, "WestBank_Base", foot + Vector2(35, 93), Vector2(146, 147), false)
				banks._hang(face, "WestBank_Entry", foot + Vector2(41, 17), Vector2(94, 146), true)
				banks._cap(host, "WestBank_Entry", foot, 1, .145)
	if samples.has("west_low_torii") and map.bodies.has("west_forge_landing"):
		# Stop at the existing soffit. The lower passage has little headroom.
		banks._hang(host, "WestBank_Vault", Vector2(1547, 3298), Vector2(233, 129), true)
		banks._hang(host, "WestBank_Spur", Vector2(1761, 3527), Vector2(107, 138), false)
	if samples.has("west_foot_platform") and map.bodies.has("west_lower_shelf"):
		banks._hang(host, "WestBank_Foot", Vector2(2812, 3460), Vector2(144, 154), false)

static func _layer(host: Node2D, label: String, depth: int) -> Node2D:
	var layer := Node2D.new()
	layer.name = label
	layer.z_index = depth
	host.add_child(layer)
	return layer
