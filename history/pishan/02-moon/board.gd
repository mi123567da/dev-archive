extends RefCounted

var vista = preload("res://vista.gd").new()
var relics = preload("res://relics.gd").new()

const FLIGHT: float = 0.23
const SLASH: float = 0.62
const REACH: float = 480.0
const FIELD: Rect2 = Rect2(64.0, 116.0, 1152.0, 492.0)
const INK: Color = Color("092332")
const GOLD: Color = Color("ffce69")
const IVORY: Color = Color("fff6d5")
const AZURE: Color = Color("63dcff")
const JADE: Color = Color("64ffd3")
const CINNABAR: Color = Color("ff4936")
const HUB: Vector2 = Vector2(908.0, 396.0)
const MOON: Vector2 = Vector2(920.0, 130.0)
const RIM: float = 220.0


func paint(c: CanvasItem, run, t: float, target: Vector2, aiming: bool, age: float, shot: Dictionary, guide: Vector2) -> void:
	var origin: Vector2 = run.pos
	var active: bool = age >= 0.0 and age <= SLASH and shot.get("valid", false) and shot.get("end") == origin
	var source: Vector2 = shot["from"] if active else origin
	var fraction: float = clampf(age / FLIGHT, 0.0, 1.0) if active else 1.0
	var flying: bool = active and age < FLIGHT
	var ready: bool = not flying and not run.won and not run.failed
	var preview: Dictionary = run.preview(target) if ready and aiming and target.is_finite() else {}
	var landing: Vector2 = preview.get("end", origin)
	var direction: Vector2 = source.direction_to(origin)
	if landing != origin:
		direction = origin.direction_to(landing)
	elif not active and run.path.size() > 1:
		var previous: Vector2 = run.path[-2]
		direction = previous.direction_to(origin)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT

	var history_size: int = run.path.size() - (1 if flying else 0)
	for index: int in range(1, history_size):
		c.draw_line(run.path[index - 1], run.path[index], Color(GOLD, 0.115), 1.2, true)
	if not preview.is_empty():
		_reach_arc(c, origin)
	if ready and guide != Vector2(-1, -1) and guide.is_finite():
		var hint: Dictionary = run.preview(guide)
		if hint["valid"]:
			_guide(c, origin, hint["end"], t, aiming)

	var opened: bool = run.gold.is_empty()
	if opened and flying:
		for stone: Vector2 in shot["hits"]:
			if age < _contact_time(source, origin, stone):
				opened = false
				break
	_paint_relics(c, run, t, preview, opened)
	if active:
		vista.slash(c, source, origin, fraction, age)
		_impacts(c, source, origin, t, age, shot["hits"], "gold", GOLD)
		_impacts(c, source, origin, t, age, shot["lights"], "blue", AZURE)
	if preview.get("valid", false) or preview.get("blocked", false):
		var tint: Color = CINNABAR if preview["blocked"] else (JADE if preview["win"] else GOLD)
		_dashes(c, origin, landing, Vector2.ZERO, t, tint, 1.0)
		_reticle(c, landing, tint, t, origin.distance_to(landing))
	vista.hero(c, source.lerp(origin, fraction), t, fraction if flying else -1.0, direction, 1.0)


func _paint_relics(c: CanvasItem, run, t: float, preview: Dictionary, opened: bool) -> void:
	var hits: Array = preview.get("hits", [])
	var lights: Array = preview.get("lights", [])
	var blocked: bool = preview.get("blocked", false)
	var winning: bool = preview.get("win", false)
	relics.paint(c, "open" if opened else "gate", run.gate, t, winning)
	if winning:
		_focus(c, run.gate, 54.0, JADE, t)
	for stone: Vector2 in run.gold:
		var struck: bool = hits.has(stone)
		relics.paint(c, "gold", stone, t, struck)
		if struck:
			_focus(c, stone, 37.0, GOLD, t)
	for lamp: Vector2 in run.blue:
		var lit: bool = lights.has(lamp)
		relics.paint(c, "blue", lamp, t, lit)
		if lit:
			_focus(c, lamp, 33.0, AZURE, t)
	for seal: Vector2 in run.red:
		var danger: bool = false
		if blocked:
			var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(seal, run.pos, preview["end"])
			danger = nearest.distance_to(seal) <= 35.0
		if danger:
			c.draw_circle(seal, 35.0, Color(CINNABAR, 0.22))
		relics.paint(c, "red", seal, t, danger)
		if danger:
			c.draw_arc(seal, 35.0, 0.0, TAU, 64, CINNABAR, 2.3, true)
			_focus(c, seal, 35.0, CINNABAR, t)


func _focus(c: CanvasItem, point: Vector2, radius: float, tint: Color, t: float) -> void:
	for index: int in range(3):
		var angle: float = index * TAU / 3.0 + t * 1.6
		c.draw_arc(point, radius, angle, angle + 1.08, 18, Color(tint, 0.24), 6.0, true)
		c.draw_arc(point, radius, angle, angle + 1.08, 18, tint.lerp(IVORY, 0.56), 1.5, true)


func _reach_arc(c: CanvasItem, origin: Vector2) -> void:
	var right: float = acos(clampf((FIELD.end.x - origin.x) / REACH, 0.0, 1.0))
	var left: float = acos(clampf((origin.x - FIELD.position.x) / REACH, 0.0, 1.0))
	var down: float = asin(clampf((FIELD.end.y - origin.y) / REACH, 0.0, 1.0))
	var up: float = asin(clampf((origin.y - FIELD.position.y) / REACH, 0.0, 1.0))
	for span: Vector2 in [Vector2(-up, -right), Vector2(right, down), Vector2(PI - down, PI - left), Vector2(PI + left, PI + up)]:
		if span.y > span.x:
			c.draw_arc(origin, REACH, span.x, span.y, 48, Color(GOLD, 0.27), 1.25, true)


func _guide(c: CanvasItem, origin: Vector2, landing: Vector2, t: float, aiming: bool) -> void:
	var strength: float = 0.46 if aiming else 1.0
	var middle: Vector2 = (origin + landing) * 0.5
	var normal: Vector2 = origin.direction_to(landing).orthogonal()
	if normal.dot(FIELD.get_center() - middle) < 0.0:
		normal = -normal
	var lift: float = minf(92.0, origin.distance_to(landing) * 0.29)
	var control: Vector2 = (middle + normal * lift).clamp(FIELD.position, FIELD.end)
	var bend: Vector2 = (control - middle) * 2.0
	_dashes(c, origin, landing, bend, t, JADE, strength * 0.84)
	var pulse: float = fposmod(t * 0.86, 1.0)
	var radius: float = 28.0 + 1.6 * sin(t * 5.0)
	c.draw_arc(landing, radius + pulse * 14.0, 0.0, TAU, 56, Color(JADE, (1.0 - pulse) * strength * 0.58), 1.6, true)
	c.draw_arc(landing, radius, 0.0, TAU, 56, Color(JADE, strength * 0.8), 1.7, true)
	for index: int in range(2):
		var angle: float = t * 2.0 + index * PI
		c.draw_arc(landing, radius, angle - 0.8, angle, 16, Color(IVORY, strength), 2.6, true)
		_glint(c, landing + Vector2.from_angle(angle) * radius, 6.0, Color(IVORY, strength), angle)


func _dashes(c: CanvasItem, origin: Vector2, landing: Vector2, bend: Vector2, t: float, tint: Color, strength: float) -> void:
	var distance: float = origin.distance_to(landing)
	var curved: bool = not bend.is_zero_approx()
	var period: float = 15.0 if curved else 21.0
	var length: float = 7.0 if curved else 13.5
	var first: float = minf(distance * 0.38, 22.0)
	var last: float = distance - minf(distance * 0.33, 28.0 if curved else 17.0)
	var cursor: float = first + fposmod(t * 42.0, period) - period
	var points: PackedVector2Array = PackedVector2Array()
	while cursor < last:
		var lower: float = maxf(first, cursor) / distance
		var upper: float = minf(last, cursor + length) / distance
		if upper > lower:
			points.append(origin.lerp(landing, lower) + bend * lower * (1.0 - lower))
			points.append(origin.lerp(landing, upper) + bend * upper * (1.0 - upper))
		cursor += period
	if not points.is_empty():
		_luminous_lines(c, points, tint, strength)


func _luminous_lines(c: CanvasItem, points: PackedVector2Array, tint: Color, strength: float) -> void:
	c.draw_multiline(points, Color(INK, 0.62 * strength), 6.0)
	c.draw_multiline(points, Color(tint, 0.22 * strength), 9.0)
	c.draw_multiline(points, Color(tint, strength), 3.6)
	c.draw_multiline(points, Color(IVORY, 0.94 * strength), 1.25)


func _reticle(c: CanvasItem, point: Vector2, tint: Color, t: float, distance: float) -> void:
	var scale: float = minf(1.0, distance / 54.0)
	var radius: float = (14.0 + 0.8 * sin(t * 7.0)) * scale
	var marks: PackedVector2Array = PackedVector2Array()
	c.draw_arc(point, radius, 0.0, TAU, 48, Color(INK, 0.8), 4.5, true)
	c.draw_arc(point, radius, 0.0, TAU, 48, tint, 2.1, true)
	for index: int in range(4):
		var axis: Vector2 = Vector2.from_angle(index * PI * 0.5)
		marks.append(point + axis * radius * 0.45)
		marks.append(point + axis * radius * 1.58)
	_luminous_lines(c, marks, tint, 1.0)
	c.draw_circle(point, 3.4, tint)
	c.draw_circle(point, 1.8, IVORY)


func _contact_time(source: Vector2, landing: Vector2, point: Vector2) -> float:
	var travel: Vector2 = landing - source
	return FLIGHT * clampf((point - source).dot(travel) / maxf(travel.length_squared(), 1.0), 0.0, 1.0)


func _impacts(c: CanvasItem, source: Vector2, landing: Vector2, t: float, age: float, points: Array, kind: String, tint: Color) -> void:
	for point: Vector2 in points:
		var elapsed: float = age - _contact_time(source, landing, point)
		if elapsed < 0.0:
			relics.paint(c, kind, point, t, true)
		elif elapsed < SLASH - FLIGHT:
			_burst(c, point, source.direction_to(landing), tint, elapsed / (SLASH - FLIGHT))


func _burst(c: CanvasItem, point: Vector2, direction: Vector2, tint: Color, phase: float) -> void:
	var fade: float = 1.0 - phase
	var spread: float = 1.0 - fade * fade
	var spin: float = point.x * 0.037 + point.y * 0.051
	var radius: float = 13.0 + 52.0 * spread
	c.draw_circle(point, radius, Color(tint, 0.28 * fade * fade))
	c.draw_arc(point, radius, 0.0, TAU, 48, Color(tint, 0.85 * fade * fade), 2.5, true)
	_glint(c, point, 46.0 * fade * fade, Color(IVORY, fade), direction.angle())
	if fade < 0.025:
		return
	for index: int in range(12):
		var variation: float = 0.5 + 0.5 * sin(spin + index * 13.73)
		var radial: Vector2 = Vector2.from_angle(spin + index * TAU / 12.0 + variation * 0.26)
		var travel: Vector2 = radial * (37.0 + variation * 52.0) + direction * 24.0
		var shard: Vector2 = point + travel * spread + Vector2.DOWN * (33.0 * phase * phase)
		var axis: Vector2 = radial.rotated(phase * (variation - 0.5) * 6.0)
		var tip: Vector2 = axis * (5.0 + 10.0 * variation) * fade
		var edge: Vector2 = axis.orthogonal() * (2.3 + variation) * fade
		c.draw_line(shard - travel * 0.24 * fade, shard, Color(tint, 0.6 * fade), 1.6, true)
		var color := Color(tint.lerp(IVORY, variation), fade)
		c.draw_primitive(PackedVector2Array([shard + tip, shard + edge, shard - tip, shard - edge]),
			PackedColorArray([color, color, color, color]), PackedVector2Array())
		if index % 3 == 0:
			_glint(c, shard, 9.0 * fade, Color(IVORY, fade), spin + phase)


func _glint(c: CanvasItem, point: Vector2, size: float, tint: Color, angle: float) -> void:
	if size < 1.5:
		return
	var axis: Vector2 = Vector2.from_angle(angle) * size
	var side: Vector2 = axis.orthogonal() * 0.64
	c.draw_colored_polygon(PackedVector2Array([
		point + axis, point + (axis + side) * 0.14, point + side, point + (side - axis) * 0.14,
		point - axis, point - (axis + side) * 0.14, point - side, point + (axis - side) * 0.14
	]), tint)


func paint_menu(c: CanvasItem, t: float) -> void:
	var tilt: float = -0.53 + 0.054 * sin(t * 0.28)
	var meridian: float = -1.92 + 0.08 * sin(t * 0.21)
	var sun: Vector2 = HUB + Vector2.from_angle(tilt) * (RIM - 18.0)
	var breath: float = sin(t * 1.65)
	_star_chart(c, t)
	_hoop(c, tilt, 72.0, PI, 0.44)
	_hoop(c, meridian, 100.0, PI, 0.38)
	_engraved_rim(c, t)
	_silk(c, t, true)
	_rock(c, Vector2(-179.0, 24.0), 14.0, -0.32, t)
	_rock(c, Vector2(136.0, 112.0), 10.0, 0.41, t + 1.8)
	_hoop(c, meridian, 100.0, 0.0, 0.64)
	_hoop(c, tilt, 72.0, 0.0, 0.95)
	_luminaries(c, sun, t)
	_silk(c, t, false)
	_rock(c, Vector2(-145.0, 126.0), 20.0, 0.22, t + 3.2)
	_rock(c, Vector2(-179.0, 106.0), 6.0, -0.5, t + 4.2)
	_rock(c, Vector2(187.0, 39.0), 17.0, -0.36, t + 2.6)
	vista.hero(c, HUB + Vector2(0.0, breath * 4.5), t, 0.46 + breath * 0.025, Vector2.from_angle(tilt), 2.8)


func _star_chart(c: CanvasItem, t: float) -> void:
	var rotation: float = 0.066 * sin(t * 0.23)
	for index: int in range(48):
		var angle: float = index * 2.39996 + rotation
		var distance: float = 98.0 + fposmod(index * 37.9, 96.0)
		var star: Vector2 = HUB + Vector2.from_angle(angle) * distance
		var light: float = 0.64 + 0.32 * sin(index * 5.9 + t * 1.9)
		c.draw_circle(star, 0.65 + light * 0.85, Color(IVORY, light))
	var dipper: PackedVector2Array = PackedVector2Array([
		Vector2(-165, -57), Vector2(-137, -101), Vector2(-99, -86), Vector2(-114, -51),
		Vector2(-69, -99), Vector2(-51, -132), Vector2(-16, -148)
	])
	for index: int in range(dipper.size()):
		dipper[index] = HUB + dipper[index].rotated(rotation)
	c.draw_polyline(PackedVector2Array([
		dipper[2], dipper[3], dipper[0], dipper[1], dipper[2], dipper[4], dipper[5], dipper[6]
	]), Color(GOLD, 0.52), 1.0, true)
	for index: int in range(dipper.size()):
		var star: Vector2 = dipper[index]
		c.draw_circle(star, 5.5, Color(GOLD, 0.17))
		_glint(c, star, 4.7 + 1.4 * sin(t * 2.0 - index), IVORY, rotation)


func _engraved_rim(c: CanvasItem, t: float) -> void:
	var pole: Vector2 = HUB.direction_to(MOON)
	var spindle: Vector2 = HUB - pole * RIM
	c.draw_line(HUB + pole * RIM, spindle, Color(GOLD, 0.36), 1.1, true)
	c.draw_arc(HUB, RIM, 0.0, TAU, 192, Color(INK, 0.48), 5.5, true)
	c.draw_arc(HUB, RIM, 0.0, TAU, 192, Color(GOLD, 0.96), 2.2, true)
	c.draw_arc(HUB, RIM - 15.0, 0.0, TAU, 176, Color(GOLD, 0.74), 1.15, true)
	c.draw_arc(HUB, RIM - 21.0, 0.0, TAU, 176, Color(GOLD, 0.38), 0.9, true)
	var major: PackedVector2Array = PackedVector2Array()
	var minor: PackedVector2Array = PackedVector2Array()
	for index: int in range(168):
		var angle: float = pole.angle() + TAU * index / 168.0 + t * 0.022
		var axis: Vector2 = Vector2.from_angle(angle)
		var outer: Vector2 = HUB + axis * (RIM - 2.0)
		if index % 6 == 0:
			major.append(outer)
			major.append(HUB + axis * (RIM - 15.0))
		else:
			minor.append(outer)
			minor.append(outer - axis * (8.0 if index % 3 == 0 else 4.0))
	c.draw_multiline(minor, Color(GOLD, 0.56), 1.0)
	c.draw_multiline(major, Color(IVORY, 0.9), 1.65)
	for index: int in range(4):
		var angle: float = pole.angle() + index * PI * 0.5
		var pivot: Vector2 = HUB + Vector2.from_angle(angle) * RIM
		c.draw_arc(HUB, RIM + 5.0, angle - 0.32, angle + 0.32, 42, Color(GOLD, 0.72), 1.0, true)
		_glint(c, pivot, 12.0, GOLD, angle)
		c.draw_circle(pivot, 2.5, IVORY)
	var finial: Vector2 = spindle - pole * 27.0
	c.draw_line(spindle, finial, GOLD, 1.4, true)
	_glint(c, finial, 9.0, IVORY, pole.angle())


func _hoop(c: CanvasItem, tilt: float, depth: float, start: float, strength: float) -> void:
	var outer: PackedVector2Array = PackedVector2Array()
	var inner: PackedVector2Array = PackedVector2Array()
	for index: int in range(73):
		var angle: float = start + PI * index / 72.0
		var offset: Vector2 = Vector2(RIM * cos(angle), depth * sin(angle)).rotated(tilt)
		outer.append(HUB + offset)
		inner.append(HUB + offset * 0.955)
	c.draw_polyline(outer, Color(INK, 0.52 * strength), 5.0, true)
	c.draw_polyline(outer, Color(GOLD, strength), 2.1, true)
	c.draw_polyline(inner, Color(IVORY, strength * 0.75), 0.95, true)


func _luminaries(c: CanvasItem, sun: Vector2, t: float) -> void:
	var facing: float = MOON.direction_to(sun).angle()
	var crescent: PackedVector2Array = PackedVector2Array()
	for index: int in range(49):
		var angle: float = PI * (index / 48.0 - 0.5)
		crescent.append(MOON + Vector2.from_angle(facing + angle) * 45.0)
	for index: int in range(47, 0, -1):
		var angle: float = PI * (index / 48.0 - 0.5)
		crescent.append(MOON + Vector2(34.0 * cos(angle), 45.0 * sin(angle)).rotated(facing))
	c.draw_circle(MOON, 45.0, Color(IVORY, 0.16))
	c.draw_arc(MOON, 46.0, 0.0, TAU, 96, Color(IVORY, 0.8), 1.2, true)
	c.draw_colored_polygon(crescent, Color(IVORY, 0.9))
	c.draw_arc(MOON, 51.0, facing - 1.32, facing + 0.45, 48, Color(GOLD, 0.74), 1.2, true)
	_glint(c, MOON + Vector2.from_angle(facing) * 44.0, 11.0 + sin(t * 2.0), IVORY, facing)
	c.draw_circle(sun, 49.0, Color(GOLD, 0.08))
	c.draw_circle(sun, 31.0, Color(GOLD, 0.2))
	c.draw_circle(sun, 19.0, Color("ffa441"))
	c.draw_circle(sun, 16.0, GOLD)
	c.draw_circle(sun, 12.5, IVORY)
	c.draw_arc(sun, 23.0, 0.0, TAU, 56, GOLD, 1.2, true)
	for index: int in range(24):
		var axis: Vector2 = Vector2.from_angle(index * TAU / 24.0 + t * 0.12)
		var length: float = 37.0 if index % 4 == 0 else 28.0
		c.draw_line(sun + axis * 24.0, sun + axis * length, Color(GOLD, 0.82), 1.25, true)


func _silk(c: CanvasItem, t: float, behind: bool) -> void:
	const TOP_DARK: Color = Color("194e62")
	const TOP_LIGHT: Color = Color("62d7c3")
	const BOTTOM_DARK: Color = Color("092c42")
	const BOTTOM_LIGHT: Color = Color("187575")
	var top: PackedVector2Array = PackedVector2Array()
	var bottom: PackedVector2Array = PackedVector2Array()
	var thread: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var wave: float = 0.23 * sin(t * 1.1)
	for index: int in range(65):
		var offset: float = index / 32.0 - 1.0
		var ripple: float = sin(offset * 7.9 - t * 1.25)
		var height: float = 74.0 - 98.0 * offset + 48.0 * sin(offset * 3.65 + wave) + 7.0 * ripple
		if behind:
			height = 94.0 - 76.0 * offset - 42.0 * sin(offset * 3.5 - wave) + 8.0 * ripple
		var sheen: float = 0.5 + 0.5 * cos(offset * 8.0 - t * 0.86)
		var width: float = 0.35 + (1.0 - offset * offset) * (6.0 + 13.0 * sheen) * (0.57 if behind else 1.0)
		var point: Vector2 = HUB + Vector2(offset * 266.0, height)
		top.append(point + Vector2.UP * width)
		bottom.append(point + Vector2.DOWN * width)
		thread.append(point + Vector2.UP * width * (0.49 + 0.18 * ripple))
		colors.append(TOP_DARK.lerp(TOP_LIGHT, sheen))
	bottom.reverse()
	var fabric: PackedVector2Array = top.duplicate()
	fabric.append_array(bottom)
	for index: int in range(bottom.size()):
		colors.append(BOTTOM_DARK.lerp(BOTTOM_LIGHT, 0.5 + 0.5 * sin(index * 0.15 + t)))
	c.draw_polygon(fabric, colors)
	c.draw_polyline(top, GOLD, 1.8 if behind else 2.3, true)
	c.draw_polyline(bottom, Color(AZURE, 0.72), 1.2, true)
	c.draw_polyline(thread, Color(IVORY, 0.74), 1.0, true)
	var glint_index: int = roundi(32.0 + 21.0 * sin(t * 0.58 + (PI if behind else 0.0)))
	_glint(c, top[glint_index], 6.5, IVORY, 0.35)


func _rock(c: CanvasItem, offset: Vector2, radius: float, tilt: float, phase: float) -> void:
	var point: Vector2 = HUB + offset + Vector2(2.0 * cos(phase), 5.0 * sin(phase * 1.35))
	var across: Vector2 = Vector2.from_angle(tilt + sin(phase) * 0.14) * radius
	var down: Vector2 = -across.orthogonal()
	var west: Vector2 = point - across - down * 0.25
	var peak: Vector2 = point - across * 0.27 - down * 0.72
	var east: Vector2 = point + across * 0.88 - down * 0.46
	var ridge: Vector2 = point + across * 0.12 - down * 0.07
	var heel: Vector2 = point + across * 0.51 + down * 0.54
	var base: Vector2 = point - across * 0.18 + down
	var edge: Vector2 = point - across * 0.73 + down * 0.41
	c.draw_colored_polygon(PackedVector2Array([west, peak, east, heel, base, edge]), INK)
	c.draw_colored_polygon(PackedVector2Array([west, peak, east, ridge]), Color("548184"))
	c.draw_colored_polygon(PackedVector2Array([ridge, east, heel, base]), Color("245364"))
	c.draw_colored_polygon(PackedVector2Array([west, ridge, edge]), Color("153a4a"))
	c.draw_polyline(PackedVector2Array([west, peak, east, ridge]), Color(GOLD, 0.94), 1.55, true)
