extends Node2D

const INK: Color = Color("081e29")
const BRONZE: Color = Color("855533")
const GOLD: Color = Color("efbc72")
const MOON: Color = Color("fff6d5")
const BODY_RADIUS: float = 32.0
const ORBIT_RADIUS: float = 39.0
const GAUGE_RADIUS: float = 43.0
const GAUGE_START: float = -PI + 0.42
const GAUGE_END: float = -0.42
const GAUGE_STEPS: int = 48
const HEALTH_SLOTS: int = 5

var show_fx := true
var _guardian: Node
var _trial: Node
var _duration: float = 0.0
var _charge: float = 0.0
var _iris_recover := 0.0
var _health: int = HEALTH_SLOTS
var _impact: float = 0.0
var _turn: float = 0.0
var _sword: bool = false
var _light: Color
var _seal: Color

var _near_ring: PackedVector2Array
var _far_ring: PackedVector2Array
var _gauge: PackedVector2Array
var _engraving: PackedVector2Array
var _jade: PackedVector2Array
var _jade_colors: PackedColorArray
var _reflection: PackedVector2Array
var _wisp: PackedVector2Array
var _sockets: PackedVector2Array
var _lozenge: PackedVector2Array = PackedVector2Array([
	Vector2(0, -5.2), Vector2(4.6, 0), Vector2(0, 5.2), Vector2(-4.6, 0)
])
var _crest: PackedVector2Array = PackedVector2Array([
	Vector2(-13, -25), Vector2(-10, -28), Vector2(-7, -28), Vector2(-7, -31),
	Vector2(-4, -31), Vector2(0, -35), Vector2(4, -31), Vector2(7, -31),
	Vector2(7, -28), Vector2(10, -28), Vector2(13, -25)
])
var _bow: PackedVector2Array = PackedVector2Array([
	Vector2(-12, 2), Vector2(-9, 3), Vector2(-6, -2), Vector2(0, -5),
	Vector2(6, -2), Vector2(9, 3), Vector2(12, 2)
])
var _bowstring: PackedVector2Array = PackedVector2Array([
	Vector2(-11, 2.5), Vector2(0, 9), Vector2(11, 2.5)
])
var _arrowhead: PackedVector2Array = PackedVector2Array([
	Vector2(-4, -8), Vector2(0, -13), Vector2(4, -8)
])
var _blade: PackedVector2Array = PackedVector2Array([
	Vector2(0, -14), Vector2(3.6, -7), Vector2(1.6, 4),
	Vector2(-1.6, 4), Vector2(-3.6, -7)
])
var _hilt: PackedVector2Array = PackedVector2Array([
	Vector2(-9, 1), Vector2(-6, 5), Vector2(0, 6), Vector2(6, 5), Vector2(9, 1)
])
var _crack: PackedVector2Array = PackedVector2Array([
	Vector2(16, -18), Vector2(11, -16), Vector2(12, -13), Vector2(7, -10)
])
var _chip: PackedVector2Array = PackedVector2Array([
	Vector2(0, -3), Vector2(1.7, 1), Vector2(-1.2, 2)
])


func _ready() -> void:
	_guardian = get_parent()
	_trial = _guardian.get_parent()
	var controller: Script = _trial.get_script() as Script
	while controller != null and _duration <= 0.0:
		_duration = float(controller.get_script_constant_map().get(&"TELEGRAPH_SECONDS", 0.0))
		controller = controller.get_base_script()
	_near_ring = _arc(ORBIT_RADIUS, 0.0, PI, 36)
	_far_ring = _arc(ORBIT_RADIUS, PI, TAU, 36)
	_gauge = _arc(GAUGE_RADIUS, GAUGE_START, GAUGE_END, GAUGE_STEPS)
	_jade = _arc(24.5, 0.0, TAU * 47.0 / 48.0, 47)
	_jade_colors.resize(_jade.size())
	_reflection = _arc(22.6, -2.84, -1.69, 18)
	_wisp = _arc(19.5, 0.12, 1.39, 16)
	for index in range(16):
		var radial: Vector2 = Vector2.UP.rotated(TAU * float(index) / 16.0)
		_engraving.append(radial * (25.8 if index % 4 == 0 else 27.2))
		_engraving.append(radial * 29.1)
	for slot in range(HEALTH_SLOTS):
		_sockets.append(Vector2.DOWN.rotated((2.0 - float(slot)) * 0.3) * 38.0)
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()


func _arc(radius: float, start: float, finish: float, steps: int) -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	points.resize(steps + 1)
	for index in range(steps + 1):
		points[index] = Vector2.from_angle(lerpf(start, finish, float(index) / steps)) * radius
	return points


func _sync_visibility() -> void:
	var showing: bool = is_visible_in_tree()
	set_process(showing)
	if not showing:
		return
	_sample_trial(true)
	queue_redraw()


func _set_palette(sword: bool) -> void:
	_sword = sword
	_light = Color("9adeff") if sword else Color("72ffe0")
	_seal = Color("e8f7ff") if sword else MOON
	var shade: Color = Color("162951") if sword else Color("093946")
	for index in range(_jade.size()):
		var strength: float = 0.53 - _jade[index].dot(Vector2(0.5, 0.85)) / 54.0
		_jade_colors[index] = shade.lerp(_light, strength)


func _sample_trial(reset: bool = false) -> void:
	var remaining: int = clampi(int(_guardian.get(&"health")), 0, HEALTH_SLOTS)
	if reset or remaining != _health:
		_impact = 1.0 if not reset and remaining < _health else 0.0
		_health = remaining
	var room: Variant = _trial.get(&"sword_room")
	var sword: bool = room is bool and bool(room)
	if reset or sword != _sword:
		_set_palette(sword)
	if _duration > 0.0:
		var previous_charge := _charge
		_charge = clampf(float(_trial.get(&"attack_phase")) / _duration, 0.0, 1.0)
		if reset:
			_iris_recover = 0.0
		elif previous_charge>0.85 and _charge<0.1:
			_iris_recover=1.0


func _process(delta: float) -> void:
	_iris_recover=maxf(0.0,_iris_recover-delta/0.14)
	_turn = fposmod(_turn + delta * 0.86, TAU)
	_impact = maxf(0.0, _impact - delta * 3.6)
	_sample_trial()
	queue_redraw()


func _draw() -> void:
	var tilt: float = 0.29 * sin(_turn)
	var squash: float = 0.57 + 0.065 * cos(_turn)
	var pulse: float = 0.5 + 0.5 * sin(_turn * 3.0)
	if show_fx: sink.draw_circle(Vector2.ZERO, 40.0 + 2.0 * pulse, Color(_light, 0.055 + 0.05 * _charge))
	if show_fx: sink.draw_circle(Vector2.ZERO, 35.0, Color(_light, 0.12 + 0.08 * pulse))
	_draw_ring(false, tilt, squash)
	_draw_jade(pulse)
	_draw_seal()
	_draw_damage()
	_draw_ring(true, tilt, squash)
	_draw_iris()
	if show_fx:
		_draw_gauge()
		_draw_health()

func iris_progress() -> float:
	return maxf(smoothstep(0.12,0.94,_charge),smoothstep(0.0,0.90,_iris_recover))

func iris_tip(dir: float) -> Vector2:
	var p := iris_progress()
	return Vector2(-40.0-15.0*p,dir*(21.0-21.0*p)+12.0*p)

func _draw_iris() -> void:
	# Both sword and bow controllers spawn the shot exactly 55 px left, 12 px down.
	var progress := iris_progress()
	for sign_y in [-1.0,1.0]:
		var dir: float = sign_y
		var a := Vector2(-23,dir*19)
		var b := Vector2(-31.0-7*progress,dir*(29.0-16*progress)+8*progress)
		var tip := iris_tip(dir)
		var inner := b+Vector2(4.0,-dir*6)
		sink.draw_colored_polygon(PackedVector2Array([a,b,tip,inner]),BRONZE)
		sink.draw_polyline(PackedVector2Array([a,b,tip]),GOLD,2.4,true)
		sink.draw_line(inner,tip,MOON,1.25,true)


func _draw_ring(front: bool, tilt: float, squash: float) -> void:
	var band: PackedVector2Array = _near_ring if front else _far_ring
	var flatten: Vector2 = Vector2(1.0, squash)
	sink.draw_set_transform(Vector2(0, 1.1), tilt, flatten)
	sink.draw_polyline(band, INK, 7.0, true)
	sink.draw_set_transform(Vector2.ZERO, tilt, flatten)
	sink.draw_polyline(band, BRONZE, 5.4, true)
	sink.draw_polyline(band, GOLD if front else Color("bb8d57"), 3.2, true)
	sink.draw_polyline(band, Color("426660"), 1.35, true)
	sink.draw_set_transform(Vector2.ZERO, 0.0)
	for index in range(3):
		var angle: float = _turn * 2.0 + TAU * float(index) / 3.0
		var radial: Vector2 = Vector2.from_angle(angle)
		if (radial.y >= 0.0) != front:
			continue
		var point: Vector2 = (radial * flatten).rotated(tilt) * ORBIT_RADIUS
		sink.draw_circle(point, 4.0, INK, true, -1.0, true)
		sink.draw_circle(point, 3.0, GOLD, true, -1.0, true)
		sink.draw_circle(point, 1.9, _light, true, -1.0, true)
		sink.draw_circle(point + Vector2(-0.6, -0.6), 0.9, MOON)


func _draw_jade(pulse: float) -> void:
	sink.draw_circle(Vector2.ZERO, BODY_RADIUS, INK, true, -1.0, true)
	sink.draw_circle(Vector2.ZERO, 30.5, BRONZE, true, -1.0, true)
	sink.draw_circle(Vector2(0, -0.8), 29.4, GOLD, true, -1.0, true)
	sink.draw_circle(Vector2.ZERO, 28.0, Color("305053"), true, -1.0, true)
	sink.draw_multiline(_engraving, GOLD, 1.5)
	sink.draw_circle(Vector2.ZERO, 25.9, INK, true, -1.0, true)
	sink.draw_polygon(_jade, _jade_colors)
	sink.draw_polyline(_crest, INK, 4.5, true)
	sink.draw_polyline(_crest, GOLD, 1.8, true)
	sink.draw_circle(Vector2(0, -29), 2.1, _light, true, -1.0, true)
	sink.draw_polyline(_reflection, Color(MOON, 0.67), 2.0, true)
	sink.draw_set_transform(Vector2.ZERO, _turn * 2.0)
	sink.draw_polyline(_wisp, Color(_light, 0.7), 1.7, true)
	sink.draw_circle(_wisp[0], 2.5 + pulse, Color(_light, 0.32))
	sink.draw_circle(_wisp[0], 1.45, MOON, true, -1.0, true)
	sink.draw_set_transform(Vector2.ZERO, 0.0)
	sink.draw_circle(Vector2.ZERO, 16.8, Color(_light, 0.57), true, -1.0, true)
	sink.draw_circle(Vector2.ZERO, 15.5, Color(INK, 0.88), true, -1.0, true)


func _draw_seal() -> void:
	sink.draw_circle(Vector2.ZERO, 13.5, Color(_light, 0.06 + 0.22 * _charge * _charge))
	if _sword:
		sink.draw_colored_polygon(_blade, _seal)
		sink.draw_line(Vector2(0, -9), Vector2(0, 4), Color("4785af"), 1.25, true)
		sink.draw_line(Vector2(0, 5), Vector2(0, 12), GOLD, 2.6, true)
		sink.draw_polyline(_hilt, GOLD, 2.4, true)
		sink.draw_circle(Vector2(0, 11), 2.0, _seal, true, -1.0, true)
	else:
		sink.draw_polyline(_bowstring, _light, 1.45, true)
		sink.draw_polyline(_bow, GOLD, 2.7, true)
		sink.draw_line(Vector2(0, 12), Vector2(0, -12), _seal, 2.2, true)
		sink.draw_polyline(_arrowhead, _seal, 2.3, true)


func _draw_damage() -> void:
	for index in range(HEALTH_SLOTS - _health):
		sink.draw_set_transform(Vector2.ZERO, float(index) * 2.4)
		sink.draw_polyline(_crack, INK, 2.1, true)
		sink.draw_polyline(_crack, Color(_light, 0.54 + 0.46 * _impact), 0.95, true)
	if _impact > 0.0:
		var travel: float = 1.0 - _impact
		for index in range(6):
			var side: float = 1.0 if index < 3 else -1.0
			var angle: float = (float(index % 3) - 1.0) * 0.33 - 0.1
			var point: Vector2 = Vector2(side * cos(angle), sin(angle)) * (31.0 + travel * 16.0)
			point.y += travel * travel * 5.0
			sink.draw_set_transform(point, side * (angle + travel * 4.0))
			sink.draw_colored_polygon(_chip, Color(_light if index % 2 == 0 else MOON, _impact))
	sink.draw_set_transform(Vector2.ZERO, 0.0)


func _draw_gauge() -> void:
	sink.draw_polyline(_gauge, INK, 7.0, true)
	sink.draw_polyline(_gauge, Color("546568"), 3.6, true)
	var tip: float = lerpf(GAUGE_START, GAUGE_END, _charge)
	if _charge > 0.001:
		var count: int = ceili(_charge * GAUGE_STEPS) + 1
		sink.draw_arc(Vector2.ZERO, GAUGE_RADIUS, GAUGE_START, tip, count, GOLD, 3.8, true)
	var point: Vector2 = Vector2.from_angle(tip) * GAUGE_RADIUS
	sink.draw_circle(point, 5.0 + 3.0 * _charge, Color(GOLD, 0.18 + 0.25 * _charge))
	sink.draw_circle(point, 2.4 + _charge, MOON, true, -1.0, true)
	sink.draw_circle(_gauge[GAUGE_STEPS], 2.0, GOLD if _charge > 0.88 else BRONZE, true, -1.0, true)


func _draw_health() -> void:
	for slot in range(HEALTH_SLOTS):
		var center: Vector2 = _sockets[slot]
		sink.draw_set_transform(center, 0.0)
		sink.draw_colored_polygon(_lozenge, INK)
		sink.draw_set_transform(center, 0.0, Vector2(0.75, 0.75))
		sink.draw_colored_polygon(_lozenge, GOLD if slot < _health else Color("627276"))
		sink.draw_circle(Vector2.ZERO, 2.35, MOON if slot < _health else INK, true, -1.0, true)
	sink.draw_set_transform(Vector2.ZERO, 0.0)

var sink = preload("res://render_sink.gd").new()
