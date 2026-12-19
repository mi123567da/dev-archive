extends RefCounted

var pos: Vector2
var gold: Array = []
var blue: Array = []
var red: Array = []
var gate: Vector2
var moves: int
var used: int
var won: bool
var failed: bool
var path: Array = []
var _history: Array[Dictionary] = []


func reset(level: Dictionary) -> void:
	pos = level["start"]
	gate = level["gate"]
	gold = level["gold"].duplicate()
	blue = level["blue"].duplicate()
	red = level["red"].duplicate()
	moves = level["moves"]
	used = 0
	won = gold.is_empty() and pos.distance_to(gate) <= 54.0
	failed = moves <= 0 and not won
	path = [pos]
	_history.clear()


func _contacts(points: Array, destination: Vector2, radius: float) -> Array:
	var contacts: Array = []
	for point: Vector2 in points:
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(point, pos, destination)
		if point.distance_to(closest) <= radius:
			contacts.append(point)
	return contacts


func preview(target: Vector2) -> Dictionary:
	var bounded: Vector2 = target.clamp(Vector2(64, 116), Vector2(1216, 608))
	var destination: Vector2 = pos + (bounded - pos).limit_length(480.0)
	var result: Dictionary = {
		"valid": false, "end": destination, "hits": [], "lights": [],
		"blocked": false, "win": false,
	}
	if won or failed or not target.is_finite() or pos.distance_to(destination) < 24.0:
		return result
	if not _contacts(red, destination, 35.0).is_empty():
		result["blocked"] = true
		return result

	var hits: Array = _contacts(gold, destination, 37.0)
	result["valid"] = true
	result["hits"] = hits
	result["lights"] = _contacts(blue, destination, 33.0)
	result["win"] = hits.size() == gold.size() and destination.distance_to(gate) <= 54.0
	return result


func commit(target: Vector2) -> Dictionary:
	var result: Dictionary = preview(target)
	if not result["valid"]:
		return result

	_history.append({"gold": gold.duplicate(), "blue": blue.duplicate(), "moves": moves})
	for stone: Vector2 in result["hits"]:
		gold.erase(stone)
	var lights: Array = result["lights"]
	for light: Vector2 in lights:
		blue.erase(light)
	pos = result["end"]
	path.append(pos)
	moves += lights.size() - 1
	used += 1
	won = result["win"]
	failed = moves <= 0 and not won
	return result


func undo() -> bool:
	if not can_undo():
		return false
	var previous: Dictionary = _history.pop_back()
	gold = previous["gold"]
	blue = previous["blue"]
	moves = previous["moves"]
	path.pop_back()
	pos = path.back()
	used -= 1
	won = false
	failed = false
	return true


func can_undo() -> bool:
	return not _history.is_empty()
