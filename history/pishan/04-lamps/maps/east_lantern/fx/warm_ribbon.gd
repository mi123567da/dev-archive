extends Node2D
## A warm filament that gathers at the landing surface.

const TRAVEL_TIME := 0.56
const SAMPLES := 28
const AMBER := Color("e99542")
const GOLD := Color("ffd084")
const HONEY := Color("fff0c6")

var _landing := Vector2.ZERO
var _bend := Vector2.ZERO
var _duration := 0.0
var _time := 0.0
var _edge_points := PackedVector2Array()
var _edge_colors := PackedColorArray()
var _core := PackedVector2Array()

func configure(landing: Vector2, lifetime: float) -> void:
	_landing = landing
	_duration = lifetime
	var normal := landing.normalized().orthogonal()
	if normal.y > 0.0:
		normal = -normal
	_bend = normal * minf(38.0, landing.length() * 0.14)
	_edge_points.resize((SAMPLES + 1) * 2)
	_edge_colors.resize((SAMPLES + 1) * 2)
	_core.resize(SAMPLES + 1)
	queue_redraw()

func advance(time: float) -> void:
	_time = time
	queue_redraw()

func _point(t: float) -> Vector2:
	return _landing * t + _bend * (4.0 * t * (1.0 - t))

func _draw() -> void:
	var travel := clampf(_time / TRAVEL_TIME, 0.0, 1.0)
	var head := travel * travel * (3.0 - 2.0 * travel)
	var arrival := clampf((_time - TRAVEL_TIME) / (_duration - TRAVEL_TIME), 0.0, 1.0)
	var fade := 1.0 - smoothstep(0.10, 1.0, arrival)
	var ignition := smoothstep(0.0, 0.09, _time)

	if head > 0.0 and _landing.length_squared() > 1.0:
		var tail := maxf(0.0, head - 0.46) + 0.35 * arrival
		_draw_trail(tail, head, ignition * fade)
		var tip := _point(head)
		var tip_alpha := ignition * (1.0 - smoothstep(0.0, 0.22, arrival))
		draw_circle(tip, 7.0, Color(AMBER, 0.14 * tip_alpha), true, -1.0, true)
		draw_circle(tip, 2.8, Color(HONEY, 0.96 * tip_alpha), true, -1.0, true)

	if arrival > 0.0:
		_draw_landing(arrival, fade)

func _draw_trail(tail: float, head: float, strength: float) -> void:
	for index in range(SAMPLES + 1):
		var fraction := float(index) / SAMPLES
		var t := lerpf(tail, head, fraction)
		var point := _point(t)
		var normal := (_landing + _bend * (4.0 - 8.0 * t)).normalized().orthogonal()
		var width := lerpf(2.0, 9.0, fraction)
		var reverse := 2 * SAMPLES + 1 - index
		var color := Color(AMBER.lerp(GOLD, fraction), fraction * strength * 0.24)
		_edge_points[index] = point + normal * width
		_edge_points[reverse] = point - normal * width
		_edge_colors[index] = color
		_edge_colors[reverse] = color
		_core[index] = point
	if head - tail > 0.001:
		draw_polygon(_edge_points, _edge_colors)
	# The dim full strand makes the direction readable while the end carries the eye.
	draw_polyline(_core, Color(AMBER, 0.40 * strength), 4.5, true)
	draw_polyline(_core, Color(GOLD, 0.77 * strength), 1.8, true)

func _draw_landing(arrival: float, fade: float) -> void:
	var strength := smoothstep(0.0, 0.19, arrival) * fade
	var spread := smoothstep(0.0, 0.74, arrival)
	var radius := lerpf(9.0, 25.0, spread)
	# Two open arcs sit on the ground plane around the exact endpoint.
	for side in 2:
		var arc := PackedVector2Array()
		for step in 15:
			var angle := PI * side + lerpf(0.19, PI - 0.19, float(step) / 14.0)
			arc.append(_landing + Vector2(cos(angle) * radius, sin(angle) * radius * 0.24))
		draw_polyline(arc, Color(AMBER, 0.22 * strength), 5.0, true)
		draw_polyline(arc, Color(GOLD, 0.83 * strength), 1.8, true)
	draw_circle(_landing, 3.2, Color(HONEY, 0.94 * strength), true, -1.0, true)
