extends Node2D

const PROPS := preload("res://maps/painted_scene_props.gd")
const REPATH_SECONDS := 0.32
const REPATH_DISTANCE := 112.0
const SAMPLE_STEP := 64.0
const LOOKAHEAD := 272.0
const GOLD := Color("ffc64a")
const LIGHT := Color("ffe385")
const CORE := Color("fffbea")

var to_trail := Vector2.ZERO
var drop_ahead := false
var _destination := ""
var _region := ""
var _origin := Vector2.ZERO
var _last_position := Vector2.ZERO
var _elapsed := 0.0
var _time := 0.0
var _points := PackedVector2Array()
var _progress := 0.0
var _landing := -1

func _ready() -> void:
	name = "TrailGuide"
	z_index = 4
	hide()

func clear() -> void:
	_destination = ""
	to_trail = Vector2.ZERO
	drop_ahead = false
	_points.clear()
	hide()

func follow(world: Node2D, destination: String, delta: float) -> void:
	if destination.is_empty():
		if not _destination.is_empty():
			clear()
		return
	var feet: Vector2 = world.player.global_position
	var changed: bool = destination != _destination or world.active_region != _region
	var teleported := feet.distance_to(_last_position) > 160.0
	_elapsed += delta
	var moved := _elapsed >= REPATH_SECONDS and feet.distance_to(_origin) >= REPATH_DISTANCE
	var refresh: bool = changed or teleported or (moved and world.player.is_on_floor())
	if refresh:
		_destination = destination
		_region = world.active_region
		_origin = feet
		_elapsed = 0.0
		_rebuild(world)
	if not _points.is_empty() and (refresh or feet != _last_position):
		_progress = _nearest_distance(feet)
	_last_position = feet
	if _points.is_empty():
		hide()
		return
	_time = fmod(_time + delta, 10.0)
	visible = _points.size() > 1 or to_trail.length() > 64.0
	if visible:
		queue_redraw()

func _rebuild(world: Node2D) -> void:
	_points.clear()
	drop_ahead = false
	_landing = -1
	var target: Dictionary = world.map_data.landmarks.get(_destination, {})
	if not target.has("surface_id"):
		return
	var route: PackedVector2Array = world.navigation.path_from(_origin, _region, String(target.surface_id))
	if route.size() < 2:
		_points = route
		return
	if route.size() >= 3 and world.player.is_on_floor():
		var turn: Vector2 = route[1]
		var after: Vector2 = route[2]
		if not is_equal_approx(turn.x, after.x):
			var fraction := inverse_lerp(turn.x, after.x, _origin.x)
			var below := turn.lerp(after, fraction)
			var depth := below.y - _origin.y
			if fraction > 0.0 and fraction < 1.0 and depth > 48.0 and depth < 205.0:
				var floor_body: StaticBody2D = world.standing_body()
				if floor_body != null and floor_body.get_meta("drop_through", false):
					route = route.slice(1)
					route[0] = below
					drop_ahead = true
	var remaining := LOOKAHEAD * 2.0
	var surfaces := _nearby_surfaces(world, route[0], remaining + SAMPLE_STEP)
	for index in range(1, route.size()):
		var start: Vector2 = route[index - 1]
		var finish: Vector2 = route[index]
		var length := start.distance_to(finish)
		var steps := ceili(length / SAMPLE_STEP)
		for step in range(0 if index == 1 else 1, steps + 1):
			var point := start.lerp(finish, float(step) / steps)
			var support := PROPS.sample_support_surface(surfaces, _region, point.x, point.y, 56.0)
			if support.is_empty():
				return
			point.y = float(support.y)
			if not _points.is_empty():
				remaining -= _points[-1].distance_to(point)
			_points.append(point)
			if remaining <= 0.0:
				return
		if _landing == -1 and LOOKAHEAD * 2.0 - remaining >= 36.0:
			_landing = _points.size() - 1

func _nearby_surfaces(world: Node2D, center: Vector2, reach: float) -> Dictionary:
	var solids: Array = []
	for solid: Dictionary in world.map_data.solids:
		if solid.region != _region or not String(solid.id).begins_with("repair_"):
			continue
		var points: PackedVector2Array = world.bodies[solid.id].get_meta("platform_points")
		if points.size() < 2:
			continue
		var bounds := Rect2(points[0], Vector2.ZERO).expand(points[-1]).grow(reach)
		if bounds.has_point(center):
			solids.append(solid)
	return {"solids": solids, "scale": world.map_scale}

func _nearest_distance(feet: Vector2) -> float:
	to_trail = _points[0] - feet
	var best := to_trail.length_squared()
	var progress := 0.0
	var distance := 0.0
	for index in range(1, _points.size()):
		var start: Vector2 = _points[index - 1]
		var finish: Vector2 = _points[index]
		var foot := Geometry2D.get_closest_point_to_segment(feet, start, finish)
		var gap := feet.distance_squared_to(foot)
		if gap < best:
			best = gap
			to_trail = foot - feet
			progress = distance + start.distance_to(foot)
		distance += start.distance_to(finish)
	return progress

func _draw() -> void:
	if _points.size() == 1:
		_glow(_points[0] - Vector2(0, 24), 5.0, 0.9)
		return
	if drop_ahead and to_trail.y > 36.0:
		_glow(_points[0] - Vector2(0, 10), 4.5, 0.75 + 0.25 * sin(_time * TAU))
	var distance := 0.0
	var next := _progress + 36.0 + fmod(_time, 1.0) * 52.0
	for index in range(1, _points.size()):
		var start: Vector2 = _points[index - 1]
		var finish: Vector2 = _points[index]
		var length := start.distance_to(finish)
		while next <= distance + length and next - _progress <= LOOKAHEAD:
			var ahead := next - _progress
			var fade := smoothstep(36.0, 88.0, ahead) * (1.0 - smoothstep(218.0, LOOKAHEAD, ahead))
			var point := start.move_toward(finish, next - distance)
			point.y -= 22.0 + 4.0 * sin(_time * TAU * 0.8 + ahead * 0.05)
			draw_circle(point - start.direction_to(finish) * 8.0, 1.6, Color(GOLD, fade * 0.8), true, -1, true)
			_glow(point, 3.3, fade)
			next += 52.0
		if index == _landing:
			var ahead := distance + length - _progress
			if ahead > 30.0 and ahead < LOOKAHEAD:
				var strength := smoothstep(30.0, 62.0, ahead) * (1.0 - smoothstep(236.0, LOOKAHEAD, ahead))
				_glow(finish - Vector2(0, 24), 5.0, strength * (0.85 + 0.15 * sin(_time * TAU)))
		distance += length
		if distance > _progress + LOOKAHEAD:
			break

func _glow(point: Vector2, radius: float, light: float) -> void:
	draw_circle(point, radius * 3.3, Color(GOLD, light * 0.15), true, -1, true)
	draw_circle(point, radius * 1.8, Color(GOLD, light * 0.4), true, -1, true)
	draw_circle(point, radius, Color(LIGHT, light), true, -1, true)
	draw_circle(point, radius * 0.54, Color(CORE, light), true, -1, true)
