extends RefCounted
## Only paint the exposed ascending edges. The altar, lower step and
## wind-lantern bank have distinct contacts. Never join the two profiles.
const RIMS := preload("res://maps/terrain_v2/moon_ledge.gd")

static func setup(host: Node2D, edges: Dictionary) -> void:
	var lower := {}
	var bank := {}
	for edge: Vector4 in edges:
		var id: String = edges[edge]
		if id not in ["east_summit", "east_summit_steps"] or edge.x >= edge.z:
			continue
		for point in [Vector2(edge.x, edge.y), Vector2(edge.z, edge.w)]:
			if id == "east_summit_steps" and point.x >= 11835 and point.x <= 11970 and point.y >= 1522.5 and point.y <= 1620:
				lower[point.x] = minf(lower.get(point.x, INF), point.y)
			elif id == "east_summit" and point.x >= 11970 and point.x <= 12405 and point.y <= 1500.7:
				bank[point.x] = minf(bank.get(point.x, INF), point.y)
	if not (lower.has(11835.0) and lower.has(11970.0) and bank.has(11970.0) and bank.has(12405.0)):
		return
	var shelf := _line(lower)
	var ridge := _line(bank)
	var rock = load("res://maps/terrain_v2/crag_banks.gd")
	rock._hang(host, "LampRoot", Vector2(12051, 1465), Vector2(157, 228), false)
	rock._hang(host, "MapleRoot", Vector2(12219, 1511), Vector2(240, 232), true)
	rock._hang(host, "RidgeEnd", Vector2(12336, 1464), Vector2(132, 217), false)
	rock._hang(host, "LampJoint", Vector2(12012, 1480), Vector2(89, 138), true)
	rock._hang(host, "AltarReturn", Vector2(11947, 1539), Vector2(81, 116), false)
	rock._strip(host, "AltarStep", shelf, 2, 110.)
	rock._strip(host, "LanternBank", ridge, 1, 192.)
	RIMS.trail(host, shelf, "AltarStep", RIMS.GREEN, 44., Color("c4d1de"))
	RIMS.trail(host, ridge, "LanternBank", RIMS.GREEN, 56., Color("e0e7e6"))
	rock._cap(host, "LanternEnd", ridge[-1], -1, .174)
	host.get_child(-1).rotation = (ridge[-1] - ridge[-2]).angle()

static func _line(samples: Dictionary) -> PackedVector2Array:
	var keys := samples.keys()
	keys.sort()
	var line := PackedVector2Array()
	for x: float in keys:
		line.append(Vector2(x, samples[x]))
	return line
