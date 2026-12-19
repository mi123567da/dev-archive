extends RefCounted
## Read-only guide over authored routes. Crossings connect only at shared landings.
var vertices: Dictionary = {}
var neighbors: Dictionary = {}
var edges: Array = []

func _init(data: Dictionary, map_scale: float) -> void:
	var seen: Dictionary = {}
	for route in data.get("main_route", []) + data.get("branch_paths", []):
		var previous := ""
		for waypoint in route.waypoints:
			var key := String(waypoint.surface_id)
			if not vertices.has(key):
				vertices[key] = {"position": Vector2(waypoint.pos[0], waypoint.pos[1]) * map_scale, "region": route.region}
				neighbors[key] = []
			if not previous.is_empty() and previous != key:
				var pair := [previous, key]
				pair.sort()
				var edge_key := "%s:%s" % pair
				if not seen.has(edge_key):
					seen[edge_key] = true
					neighbors[previous].append(key)
					neighbors[key].append(previous)
					edges.append(pair)
			previous = key

static func destination(has_bow: bool, has_axe: bool, has_soul: bool, won: bool, region: String) -> String:
	if won:
		return ""
	if not has_bow or not has_axe:
		if region == "underworld":
			return "underworld_portal"
		return "bow" if not has_bow else "forge"
	if not has_soul:
		return "soul" if region == "underworld" else "upper_portal"
	return "underworld_portal" if region == "underworld" else "summit"

func path_from(position: Vector2, region: String, target: String) -> PackedVector2Array:
	if not vertices.has(target) or vertices[target].region != region:
		return PackedVector2Array()
	var nearest: Array = []
	var projection := Vector2.ZERO
	var best_distance := INF
	for edge in edges:
		if vertices[edge[0]].region != region:
			continue
		var point := Geometry2D.get_closest_point_to_segment(position, vertices[edge[0]].position, vertices[edge[1]].position)
		var distance := position.distance_squared_to(point)
		if distance < best_distance:
			best_distance = distance
			projection = point
			nearest = edge
	if nearest.is_empty():
		return PackedVector2Array()
	var costs: Dictionary = {}
	var previous: Dictionary = {}
	var pending: Array = []
	for key in nearest:
		costs[key] = projection.distance_to(vertices[key].position)
		pending.append(key)
	while not pending.is_empty():
		var current := String(pending[0])
		for key in pending:
			if costs[key] < costs[current]:
				current = key
		pending.erase(current)
		if current == target:
			break
		for key in neighbors[current]:
			var cost: float = costs[current] + vertices[current].position.distance_to(vertices[key].position)
			if cost < float(costs.get(key, INF)):
				costs[key] = cost
				previous[key] = current
				if not pending.has(key):
					pending.append(key)
	if not costs.has(target):
		return PackedVector2Array()
	var reverse: Array[Vector2] = [vertices[target].position]
	var cursor := target
	while previous.has(cursor):
		cursor = previous[cursor]
		reverse.append(vertices[cursor].position)
	reverse.reverse()
	var result := PackedVector2Array([projection])
	for point in reverse:
		if result[-1].distance_to(point) > 0.01:
			result.append(point)
	return result
