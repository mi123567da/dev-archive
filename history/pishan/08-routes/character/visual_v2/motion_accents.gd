extends Node2D

const INK: Color = Color("395d63")
const JADE: Color = Color("a5c6c1")
const MOON: Color = Color("edf4ed")
const GOLD: Color = Color("edc482")
const WIND_SPEED: float = 560.0
const WIND_SPACING: float = 36.0
const WIND_HEIGHTS: Array[float] = [22.0, 13.0, 29.0]

enum Slot { LIFT, LAND, WIND }

class Mark:
	var pose: Transform2D = Transform2D.IDENTITY
	var strength: float = 0.0
	var duration: float = 0.0
	var remaining: float = 0.0

var _player: CharacterBody2D
var _marks: Array[Mark] = []
var _mist: GradientTexture2D
var _brush: PackedVector2Array = PackedVector2Array([
	Vector2(-42.0, -1.8), Vector2(-30.0, 0.4), Vector2(-19.0, 0.6),
	Vector2(-7.0, -0.7), Vector2.ZERO, Vector2(-8.0, 1.2),
	Vector2(-20.0, 2.5), Vector2(-31.0, 1.4)
])
var _active: bool = false
var _sampled: bool = false
var _last_foot: Vector2
var _last_normal: Vector2
var _last_vertical: float = 0.0
var _was_grounded: bool = false
var _wind_direction: float = 0.0
var _wind_gap: float = 0.0
var _next_wind: int = 0

func _ready() -> void:
	set_process(false)
	_player = get_parent() as CharacterBody2D
	if _player == null or not _player.has_method(&"is_stealth_active"):
		set_physics_process(false)
		return
	process_physics_priority = _player.process_physics_priority + 1
	show_behind_parent = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	for _index in Slot.WIND + WIND_HEIGHTS.size():
		_marks.append(Mark.new())
	var wash: Gradient = Gradient.new()
	wash.set_color(0, Color.WHITE)
	wash.set_color(1, Color(Color.WHITE, 0.0))
	wash.add_point(0.55, Color(Color.WHITE, 0.38))
	_mist = GradientTexture2D.new()
	_mist.width = 48
	_mist.height = 48
	_mist.fill = GradientTexture2D.FILL_RADIAL
	_mist.fill_from = Vector2(0.5, 0.5)
	_mist.fill_to = Vector2(1.0, 0.5)
	_mist.gradient = wash

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_DISABLED or what == NOTIFICATION_EXIT_TREE:
		clear()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		clear()

func clear() -> void:
	_sampled = false
	_wind_direction = 0.0
	_next_wind = 0
	if not _active:
		return
	for mark in _marks:
		mark.remaining = 0.0
	_active = false
	set_process(false)
	queue_redraw()

func _blocked() -> bool:
	return get_tree().paused or not is_visible_in_tree() or not _player.is_physics_processing() \
		or bool(_player.get(&"controls_frozen")) or bool(_player.get(&"awaiting_spawn_contact"))

func _process(_delta: float) -> void:
	if _blocked() or _player.global_position != _last_foot:
		clear()

func _physics_process(delta: float) -> void:
	if _blocked():
		clear()
		return
	var grounded: bool = _player.is_on_floor()
	if grounded and bool(_player.call(&"is_stealth_active")):
		clear()
		return
	var foot: Vector2 = _player.global_position
	var measured: Vector2 = _player.get_real_velocity()
	var travel: Vector2 = foot - _last_foot
	if _sampled and (travel - measured * delta).length_squared() > 1.0:
		clear()

	var had_marks: bool = _active
	if had_marks:
		_active = false
		for mark in _marks:
			mark.remaining = maxf(0.0, mark.remaining - delta)
			if mark.remaining > 0.0:
				_active = true
	var normal: Vector2 = _player.get_floor_normal() if grounded else Vector2.UP
	if _sampled:
		if _was_grounded and not grounded and _player.velocity.y < -300.0 and travel.y < 0.0:
			_stamp(Slot.LIFT, Transform2D(Vector2.UP.angle_to(_last_normal), _last_foot), 0.25, 0.83)
		elif grounded and not _was_grounded and _last_vertical > 100.0:
			var impact: float = lerpf(0.48, 1.0, smoothstep(100.0, 650.0, _last_vertical))
			_stamp(Slot.LAND, Transform2D(Vector2.UP.angle_to(normal), foot), 0.30, impact)
		_sample_wind(foot, measured, travel)
	_last_foot = foot
	_last_normal = normal
	_last_vertical = _player.velocity.y
	_was_grounded = grounded
	_sampled = true
	if had_marks != _active:
		set_process(_active)
	if had_marks or _active:
		queue_redraw()

func _stamp(slot: int, pose: Transform2D, duration: float, strength: float) -> void:
	var mark: Mark = _marks[slot]
	mark.pose = pose
	mark.duration = duration
	mark.remaining = duration
	mark.strength = strength
	_active = true

func _sample_wind(foot: Vector2, measured: Vector2, travel: Vector2) -> void:
	var speed: float = absf(measured.x)
	var stride: float = absf(travel.x)
	if speed < WIND_SPEED or is_zero_approx(stride):
		_wind_direction = 0.0
		return
	var direction: float = signf(measured.x)
	if direction != _wind_direction:
		_wind_direction = direction
		_wind_gap = 0.0
	else:
		_wind_gap -= stride
	if _wind_gap > 0.0:
		return
	var overshoot: float = fmod(-_wind_gap, WIND_SPACING)
	var tangent: float = clampf(atan2(measured.y * direction, speed), -0.65, 0.65)
	var anchor: Vector2 = foot - travel * (overshoot / stride)
	anchor -= Vector2(0.0, WIND_HEIGHTS[_next_wind])
	anchor -= Vector2.from_angle(tangent) * direction * 17.0
	var strength: float = lerpf(0.62, 1.0, smoothstep(WIND_SPEED, 820.0, speed))
	var pose: Transform2D = Transform2D(tangent, Vector2(direction * strength, 1.0), 0.0, anchor)
	_stamp(Slot.WIND + _next_wind, pose, 0.13, strength)
	_next_wind = (_next_wind + 1) % WIND_HEIGHTS.size()
	_wind_gap = WIND_SPACING - overshoot

func _draw() -> void:
	if not _active:
		return
	var from_world: Transform2D = global_transform.affine_inverse()
	for slot in _marks.size():
		var mark: Mark = _marks[slot]
		if mark.remaining <= 0.0:
			continue
		var age: float = 1.0 - mark.remaining / mark.duration
		var fade: float = mark.strength * (1.0 - smoothstep(0.04, 1.0, age))
		draw_set_transform_matrix(from_world * mark.pose)
		if slot >= Slot.WIND:
			_draw_wind(age, fade)
		else:
			_draw_dust(age, fade, mark.strength, slot == Slot.LAND)
	draw_set_transform_matrix(Transform2D.IDENTITY)

func _wash(center: Vector2, size: Vector2, tint: Color) -> void:
	draw_texture_rect(_mist, Rect2(center - size * 0.5, size), false, tint)

func _draw_dust(age: float, fade: float, strength: float, landing: bool) -> void:
	var spread: float = age * (2.0 - age) * strength
	var reach: float = 8.0 + (22.0 if landing else 13.0) * spread
	var rise: float = 2.5 + (7.0 if landing else 14.0) * spread
	var width: float = 13.0 + (23.0 if landing else 13.0) * spread
	for side_index in 2:
		var side: float = -1.0 if side_index == 0 else 1.0
		var plume: Vector2 = Vector2(side * reach, -rise * (1.0 + 0.15 * side))
		_wash(plume + Vector2(0.0, 2.0), Vector2(width * 1.3, 8.0 + rise), Color(INK, 0.23 * fade))
		_wash(plume, Vector2(width, 6.0 + rise), Color(JADE, 0.46 * fade))
		_wash(plume + Vector2(side * 4.0, -2.0), Vector2(width * 0.67, 4.0 + rise), Color(MOON, 0.46 * fade))
		var flight: float = 4.0 * age * (1.0 - age) * strength
		var chip: Vector2 = Vector2(side * (9.0 + 27.0 * age * strength), -2.0 - (11.0 + side * 3.0) * flight)
		draw_line(chip, chip + Vector2(side * 1.6, age * 2.0 - 1.0), Color(INK, 0.85 * fade), 1.7, true)
		var fleck: Vector2 = Vector2(side * (6.0 + 17.0 * age), -1.5 - (8.0 - side * 2.0) * flight)
		draw_circle(fleck, 1.0, Color(GOLD, 0.82 * fade), true, -1.0, true)

func _draw_wind(age: float, fade: float) -> void:
	_wash(Vector2(-16.0, 1.0), Vector2(42.0, 5.0 + age * 5.0), Color(JADE, 0.18 * fade))
	draw_colored_polygon(_brush, Color(MOON, 0.43 * fade))
	draw_line(Vector2(-22.0, 4.0), Vector2(-11.0, 3.0), Color(GOLD, 0.34 * fade), 1.0, true)
