extends Node2D

const PROPS := preload("res://maps/painted_scene_props.gd")
const WAYSTONE := preload("res://maps/waystone_art.gd")
const REPATH_SECONDS := 0.32
const REPATH_DISTANCE := 112.0
const SAMPLE_STEP := 64.0
const SURFACE_TOLERANCE := 56.0
const MAX_DROP := 205.0
const LOOKAHEAD := 272.0
const DESTINATIONS := {
	"bow": "弓台", "forge": "炉庭", "upper_portal": "幽冥",
	"underworld_portal": "归山", "soul": "魂台", "summit": "山顶",
}

var to_trail := Vector2.ZERO
var drop_ahead := false
var _destination := ""
var _region := ""
var _origin := Vector2.ZERO
var _last_position := Vector2.ZERO
var _elapsed := 0.0
var _time := 0.0
var scenery_mode:=0
var _support_id := 0
var _route := PackedVector2Array()
var _surfaces: Dictionary = {}
var _forks: Dictionary = {}
var _sunstone_fork := Vector2.INF
var _drop_point := Vector2.INF
var _points := PackedVector2Array()
var _progress := 0.0
var _landing := -1
var _art := WAYSTONE.new()
var _inscription := ""
var _sign_position := Vector2.ZERO
var _sign_direction := Vector2.ZERO
var _sign_distance := 0.0
var _interaction_prompt := false
var _forge_turn := false

func _ready() -> void:
	name = "TrailGuide"
	z_index = 4
	hide()

func clear() -> void:
	_destination = ""
	_region = ""
	_support_id = 0
	_elapsed = 0.0
	_progress = 0.0
	to_trail = Vector2.ZERO
	drop_ahead = false
	_drop_point = Vector2.INF
	_landing = -1
	_inscription = ""
	_route.clear()
	_points.clear()
	_surfaces.clear()
	hide()

func follow(world: Node2D, destination: String, delta: float) -> void:
	if destination.is_empty():
		if not _destination.is_empty():
			clear()
		return
	var feet: Vector2 = world.player.global_position
	var changed: bool = destination != _destination or world.active_region != _region
	var teleported := feet.distance_to(_last_position) > 160.0
	if changed or teleported:
		clear()
		_destination = destination
		_region = world.active_region
	var floor_body: StaticBody2D = world.standing_body() if world.player.is_on_floor() else null
	var support_id: int = floor_body.get_instance_id() if floor_body != null else 0
	_elapsed += delta
	var moved := _elapsed >= REPATH_SECONDS and feet.distance_to(_origin) >= REPATH_DISTANCE
	var refresh := support_id != 0 and (support_id != _support_id or moved)
	_support_id = support_id
	if refresh:
		_origin = feet
		_elapsed = 0.0
		_rebuild(world)
	if floor_body == null:
		drop_ahead = false
	elif refresh or feet != _last_position:
		var was_drop := drop_ahead
		_drop_point = _drop_landing(feet, floor_body)
		drop_ahead = _drop_point.is_finite()
		var shifted := drop_ahead and (_points.is_empty() or absf(_points[0].x - feet.x) > 20.0)
		if refresh or was_drop != drop_ahead or shifted:
			var path: PackedVector2Array = _route.slice(1) if drop_ahead else _route
			if drop_ahead:
				path[0] = _drop_point
			_sample_path(path)
	if not _points.is_empty() and (refresh or feet != _last_position):
		_progress = _nearest_distance(feet)
		if drop_ahead:
			to_trail = _drop_point - feet
		elif floor_body != null and _destination == "bow" and _region == "mountain":
			_keep_east_turn(world, floor_body, feet)
	_last_position = feet
	if _points.is_empty():
		drop_ahead = false
		to_trail = Vector2.ZERO
		hide()
		return
	_time = fmod(_time + delta * float([1.0,0.33,0.0][scenery_mode]), 10.0)
	visible = _points.size() > 1 or to_trail.length() > 64.0 or not _inscription.is_empty() or drop_ahead
	if visible:
		_interaction_prompt = (destination in ["bow", "forge"] and _inscription == DESTINATIONS[destination]
			and world.nearby_landmark() == destination and world.controls.prompt("interact") != "未设置")
		_forge_turn = _inscription == "折返" and _sign_position.is_equal_approx(world.landmark_position("forge"))
		queue_redraw()

# These two bends have no fixed waypost. The nearest segment can switch
# before the player reaches the landing, so fade only on the uphill arm.
func _keep_east_turn(world: Node2D, floor_body: StaticBody2D, feet: Vector2) -> void:
	var id := String(floor_body.get_meta("platform_id", ""))
	var bend: int
	match id:
		"repair_flight_018", "repair_landing_018", "repair_flight_019": bend = 18
		"repair_flight_021", "repair_landing_021", "repair_flight_022": bend = 21
		_: return
	var turn: Vector2 = world.navigation.vertices["repair_landing_%03d" % bend].position
	var distance := feet.distance_to(turn)
	if _inscription != "折返" and (not _inscription.is_empty() or distance > SAMPLE_STEP):
		return
	var onward: Vector2 = world.navigation.vertices["repair_landing_%03d" % (bend + 1)].position
	var uphill := id == "repair_flight_%03d" % (bend + 1)
	_inscription = "折返"
	_sign_direction = turn.direction_to(onward)
	_sign_position = turn - Vector2(0, 100)
	# Contact can alternate across the seam for a few steps.
	_sign_distance = _progress + (minf(0.0, 36.0 - distance) if uphill else distance)

func _rebuild(world: Node2D) -> void:
	_route.clear()
	var target: Dictionary = world.map_data.landmarks.get(_destination, {})
	if not target.has("surface_id"):
		return
	_route = world.navigation.path_from(_origin, _region, String(target.surface_id))
	if _route.is_empty():
		return
	_surfaces = _nearby_surfaces(world, _route[0], LOOKAHEAD * 2.0 + SAMPLE_STEP)
	if _forks.is_empty():
		for key in world.navigation.neighbors:
			var exits: Array = world.navigation.neighbors[key]
			if exits.size() > 2:
				var junction: Vector2 = world.navigation.vertices[key].position
				_forks[junction] = true
				if key == "repair_landing_004" and world.has_node("EastRidgeLandmarks/OldArcheryAltar/ForkGuide"):
					_sunstone_fork = junction

func _drop_landing(feet: Vector2, floor_body: StaticBody2D) -> Vector2:
	if _route.size() < 3 or not bool(floor_body.get_meta("drop_through", false)):
		return Vector2.INF
	var turn: Vector2 = _route[1]
	var after: Vector2 = _route[2]
	if (turn.x - _route[0].x) * (after.x - turn.x) >= 0.0:
		return Vector2.INF
	var fraction := inverse_lerp(turn.x, after.x, feet.x)
	if fraction <= 0.0 or fraction >= 1.0:
		return Vector2.INF
	var expected := turn.lerp(after, fraction).y
	if expected <= feet.y or expected > feet.y + MAX_DROP + SURFACE_TOLERANCE:
		return Vector2.INF
	var below := PROPS.sample_support_surface(_surfaces, _region, feet.x, feet.y, MAX_DROP, feet.y + 8.0)
	if below.is_empty() or String(below.surface_id) == String(floor_body.get_meta("platform_id", "")):
		return Vector2.INF
	var height := float(below.y)
	if height - feet.y <= 48.0 or height - feet.y >= MAX_DROP or absf(height - expected) > SURFACE_TOLERANCE:
		return Vector2.INF
	return Vector2(feet.x, height)

func _sample_path(route: PackedVector2Array) -> void:
	_points.clear()
	_landing = -1
	_inscription = ""
	var remaining := LOOKAHEAD * 2.0
	for index in range(route.size()):
		var finish: Vector2 = route[index]
		var start: Vector2 = route[index - 1] if index > 0 else finish
		var steps := maxi(1, ceili(start.distance_to(finish) / SAMPLE_STEP))
		for step in range(1, steps + 1):
			var point := start.lerp(finish, float(step) / steps)
			var support := PROPS.sample_support_surface(_surfaces, _region, point.x, point.y, SURFACE_TOLERANCE)
			if support.is_empty():
				return
			point.y = float(support.y)
			if not _points.is_empty():
				remaining -= _points[-1].distance_to(point)
			_points.append(point)
			if remaining <= 0.0:
				return
		var distance := LOOKAHEAD * 2.0 - remaining
		if _landing == -1 and distance >= 36.0:
			_landing = _points.size() - 1
		if not _inscription.is_empty() or drop_ahead:
			continue
		_sign_direction = Vector2.ZERO
		if index == route.size() - 1:
			_inscription = String(DESTINATIONS.get(_destination, "抵达"))
		else:
			_sign_direction = finish.direction_to(route[index + 1])
			if (finish.x - start.x) * _sign_direction.x < 0.0:
				_inscription = "折返"
			elif _forks.has(finish) and not (_destination == "bow" and finish == _sunstone_fork):
				_inscription = "上行" if _sign_direction.y < 0.0 else "下行"
		if not _inscription.is_empty():
			_sign_position = _points[-1]
			_sign_distance = distance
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
	var pulse := 0.5 + 0.5 * sin(_time * TAU)
	var distance := 0.0
	var next := _progress + 36.0 + fmod(_time, 1.0) * 84.0
	for index in range(1, _points.size()):
		var start: Vector2 = _points[index - 1]
		var finish: Vector2 = _points[index]
		var length := start.distance_to(finish)
		while next <= distance + length and next - _progress <= LOOKAHEAD:
			var ahead := next - _progress
			var fade := smoothstep(36.0, 77.0, ahead) * (1.0 - smoothstep(218.0, LOOKAHEAD, ahead))
			var point := start.move_toward(finish, next - distance)
			var emphasis:=1.0-smoothstep(95.0,212.0,ahead)
			var clarity:=smoothstep(0.0,38.0,absf(ahead-(_sign_distance-_progress))) if not _inscription.is_empty() else 1.0
			_art.flow(self,point,start.direction_to(finish),fade*clarity*(0.65+emphasis*0.35),_time,emphasis)
			next += 84.0
		if index == _landing and _inscription.is_empty() and not drop_ahead:
			var ahead := distance + length - _progress
			if ahead > 30.0 and ahead < LOOKAHEAD:
				_art.landing(self, finish, smoothstep(30.0, 62.0, ahead) * (1.0 - smoothstep(236.0, LOOKAHEAD, ahead)))
		distance += length
		if distance > _progress + LOOKAHEAD:
			break
	if drop_ahead:
		if _region=="mountain" and _last_position.x>6165.0 and _last_position.x<6405.0 and _last_position.y>3830.0:
			_art.landing(self,_drop_point+Vector2(0,7),0.82+0.18*pulse)
			_art.drop_chevrons(self,_last_position,pulse)
		else:
			_art.descent(self, _last_position, _drop_point, pulse)
	elif _drop_point.is_finite():
		_art.landing(self, _drop_point, 0.85)
	elif not _inscription.is_empty():
		var ahead := _sign_distance - _progress
		var fade := smoothstep(-60.0, -12.0, ahead) * (1.0 - smoothstep(232.0, LOOKAHEAD, ahead))
		# Keep the player's silhouette clear of a world-locked sign.
		var clearance:=absf(_last_position.x-_sign_position.x)
		if _region=="mountain" and _last_position.x>5205.0 and _last_position.x<6800.0 and _last_position.y>3530.0:
			fade*=smoothstep(57.0,90.0,clearance)
		# Only fade a destination when its interaction prompt is available.
		if _interaction_prompt:
			var inset := 76.0 if _destination == "forge" else 54.0
			fade *= smoothstep(inset, inset + 18.0, _last_position.distance_to(_sign_position))
		if fade > 0.0:
			# Keep the turn arrow above the workshop beacon and the raised axe.
			var at := _sign_position - Vector2(0, 126) if _forge_turn else _sign_position
			_art.signpost(self, at, _inscription, _sign_direction, fade, pulse)
	elif _points.size() == 1:
		_art.landing(self, _points[0], 0.85)
