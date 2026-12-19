extends RefCounted

const CENTER := Vector2(640.0, 360.0)
const SKY: Texture2D = preload("res://assets/sky.png")
const RIDGE: Texture2D = preload("res://assets/ridge.png")
const DAWN: Texture2D = preload("res://assets/dawn.png")
const SKY_SIZE := Vector2(1320.0, 880.0)
const RIDGE_SIZE := Vector2(1368.0, 912.0)
const DAWN_SIZE := Vector2(1392.0, 928.0)
const IDLE = [
	preload("res://assets/idle/frame_00.png"), preload("res://assets/idle/frame_01.png"),
	preload("res://assets/idle/frame_02.png"), preload("res://assets/idle/frame_03.png"),
	preload("res://assets/idle/frame_04.png"), preload("res://assets/idle/frame_05.png"),
	preload("res://assets/idle/frame_06.png"), preload("res://assets/idle/frame_07.png"),
	preload("res://assets/idle/frame_08.png"), preload("res://assets/idle/frame_09.png"),
	preload("res://assets/idle/frame_10.png"), preload("res://assets/idle/frame_11.png"),
	preload("res://assets/idle/frame_12.png"), preload("res://assets/idle/frame_13.png"),
	preload("res://assets/idle/frame_14.png"), preload("res://assets/idle/frame_15.png")
]
const JUMP = [
	preload("res://assets/jump/frame_00.png"), preload("res://assets/jump/frame_01.png"),
	preload("res://assets/jump/frame_02.png"), preload("res://assets/jump/frame_03.png"),
	preload("res://assets/jump/frame_04.png"), preload("res://assets/jump/frame_05.png"),
	preload("res://assets/jump/frame_06.png"), preload("res://assets/jump/frame_07.png"),
	preload("res://assets/jump/frame_08.png"), preload("res://assets/jump/frame_09.png"),
	preload("res://assets/jump/frame_10.png"), preload("res://assets/jump/frame_11.png"),
	preload("res://assets/jump/frame_12.png"), preload("res://assets/jump/frame_13.png"),
	preload("res://assets/jump/frame_14.png"), preload("res://assets/jump/frame_15.png")
]
const JUMP_ANCHORS = [
	Vector3(252, 292, 480), Vector3(222, 310, 480), Vector3(231, 291, 480), Vector3(236, 269, 477),
	Vector3(228, 273, 468), Vector3(252, 288, 453), Vector3(245, 293, 444), Vector3(243, 290, 447),
	Vector3(243, 276, 453), Vector3(231, 267, 465), Vector3(258, 264, 474), Vector3(252, 278, 480),
	Vector3(266, 306, 480), Vector3(257, 310, 480), Vector3(248, 293, 480), Vector3(251, 276, 480)
]
const PIXEL_SCALE := 95.0 / 408.0
const CYAN := Color(0.29, 0.89, 1.0)
const GOLD := Color(1.0, 0.77, 0.35)
const PEARL := Color(0.94, 1.0, 0.99)
const TASSELS = [
	Vector2(12.0, 113.0), Vector2(34.0, 79.0), Vector2(55.0, 128.0), Vector2(86.0, 59.0),
	Vector2(115.0, 72.0), Vector2(143.0, 29.0), Vector2(1183.0, 35.0),
	Vector2(1214.0, 74.0), Vector2(1244.0, 51.0), Vector2(1268.0, 100.0)
]

var _halo: GradientTexture2D
var _veil: ImageTexture
var _stars: PackedVector4Array = PackedVector4Array()
var _fireflies: PackedVector4Array = PackedVector4Array()
var _flowers: Array[Texture2D] = []
var _uv: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])


func _init() -> void:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.15, 0.38, 0.68, 1.0])
	falloff.colors = PackedColorArray([
		Color.WHITE, Color(Color.WHITE, 0.84), Color(Color.WHITE, 0.41),
		Color(Color.WHITE, 0.085), Color(Color.WHITE, 0.0)
	])
	_halo = GradientTexture2D.new()
	_halo.width = 192
	_halo.height = 192
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(0.5, 0.5)
	_halo.fill_to = Vector2(1.0, 0.5)
	_halo.gradient = falloff

	var shade := Image.create_empty(160, 90, false, Image.FORMAT_RGBA8)
	for row in range(90):
		var height: float = (row + 0.5) / 90.0
		var depth: float = smoothstep(0.09, 0.54, height)
		for column in range(160):
			var offset := Vector2((column + 0.5) / 80.0 - 1.0, height * 2.0 - 1.0)
			var corners: float = smoothstep(0.62, 1.42, offset.length())
			var opacity: float = 0.035 + 0.44 * depth + corners * (0.68 - 0.28 * depth)
			shade.set_pixel(column, row, Color(0.009, 0.027, 0.092, opacity))
	_veil = ImageTexture.create_from_image(shade)

	var random := RandomNumberGenerator.new()
	random.seed = 271828
	for _index in range(54):
		_stars.append(Vector4(random.randf_range(8.0, 1272.0), random.randf_range(8.0, 300.0),
				random.randf_range(0.45, 1.35), random.randf() * TAU))
	for index in range(28):
		var side: float = -1.0 if index % 2 == 0 else 1.0
		_fireflies.append(Vector4(640.0 + side * random.randf_range(356.0, 627.0),
				random.randf_range(48.0, 712.0), random.randf_range(0.65, 1.65), random.randf() * TAU))
	for tassel: Vector2 in TASSELS:
		_flowers.append(_flower_cluster(int(tassel.y) + 12, tassel.x * 0.17))


func _flower_cluster(length: int, phase: float) -> ImageTexture:
	var cluster := Image.create_empty(length + 12, 32, false, Image.FORMAT_RGBA8)
	for row in range(length):
		var stem: int = 16 + roundi(2.2 * sin(row * 0.07 + phase))
		cluster.set_pixel(row, stem, Color(0.19, 0.14, 0.39, 0.94))
	var side: float = 1.0
	for base in range(2, length, 5):
		side = -side
		var along: float = float(base) / length
		var stalk: float = 16.0 + 2.2 * sin(base * 0.07 + phase)
		var light: float = 0.19 + 0.51 * along + 0.15 * sin(base * 0.82 + phase)
		var petal := Color(0.13, 0.08, 0.29).lerp(Color(0.75, 0.56, 0.98), light)
		for depth in range(12):
			var fall: float = (depth + 0.5) / 12.0
			var middle: float = stalk + side * (7.2 - 4.3 * along) * fall
			var radius: float = (4.7 - 2.8 * along) * sin(PI * fall)
			var tint := petal.lerp(Color(0.97, 0.81, 1.0), fall * fall * 0.37)
			for column in range(floori(middle - radius), ceili(middle + radius) + 1):
				var opacity: float = clampf(radius + 0.5 - absf(column - middle), 0.0, 0.92)
				var under := cluster.get_pixel(base + depth, column)
				cluster.set_pixel(base + depth, column, under.blend(Color(tint, opacity)))
	return ImageTexture.create_from_image(cluster)


func _light(c: CanvasItem, center: Vector2, radius: Vector2, tint: Color) -> void:
	c.draw_texture_rect(_halo, Rect2(center - radius, radius * 2.0), false, tint)


func _strip(c: CanvasItem, start: Vector2, end: Vector2, first: Vector2, last: Vector2,
		tint: Color, tip: Color, texture: Texture2D = null) -> void:
	c.draw_primitive(PackedVector2Array([start - first, end - last, end + last, start + first]),
			PackedColorArray([tint, tip, tip, tint]), _uv, texture)


func backdrop(c: CanvasItem, t: float, progress: float, pointer: Vector2, finale: float) -> void:
	var climb: float = clampf(progress, 0.0, 1.0)
	var opening: float = smoothstep(0.0, 0.87, finale)
	var sunrise: float = smoothstep(0.06, 1.0, finale)
	var look: Vector2 = ((CENTER - pointer) / CENTER).clamp(-Vector2.ONE, Vector2.ONE)
	look *= 1.0 - opening
	var sky_origin := Vector2(-20.0, -33.0) + look * Vector2(4.0, 2.5)
	c.draw_texture_rect(SKY, Rect2(sky_origin, SKY_SIZE), false, Color(0.84, 0.91, 1.0))
	var moon := sky_origin + SKY_SIZE * Vector2(0.7135, 0.1855)
	_light(c, moon, Vector2.ONE * (151.0 + 7.0 * sin(t * 0.73)),
			Color(0.51, 0.82, 1.0, 0.14 + 0.07 * climb))
	_starlight(c, t, look, 1.0 - sunrise)
	if opening > 0.0:
		_morning(c, look, opening, sunrise)
	var ridge_origin := Vector2(-44.0, -9.0 - 48.0 * climb + 20.0 * opening)
	ridge_origin += look * Vector2(12.0, 7.0)
	_mountains(c, ridge_origin, opening, sunrise)
	for index in range(4):
		var bank := Vector2(106.0 + 350.0 * index + 63.0 * sin(t * 0.095 + index * 2.7),
				493.0 + 94.0 * sin(index * 4.2 + t * 0.13) - 29.0 * climb)
		_light(c, bank + look * 17.0, Vector2(397.0, 61.0 + 12.0 * index),
				Color(0.41, 0.68, 1.0, 0.22).lerp(Color(1.0, 0.78, 0.54, 0.24), sunrise))
	c.draw_texture_rect(_veil, Rect2(Vector2.ZERO, CENTER * 2.0), false,
			Color(Color.WHITE, 1.0 - 0.66 * sunrise))
	if opening > 0.0:
		_light(c, Vector2(640.0, 455.0), Vector2(6.0 + 517.0 * opening, 378.0),
				Color(1.0, 0.69, 0.31, 0.38 * opening))
	_wisteria(c, t, look, climb, sunrise)


func _starlight(c: CanvasItem, t: float, look: Vector2, night: float) -> void:
	for star: Vector4 in _stars:
		var position := Vector2(star.x, star.y) + look * 4.0
		var pulse: float = 0.5 + 0.5 * sin(star.w + t * star.z * 1.34)
		var strength: float = night * (0.15 + 0.71 * pulse * pulse)
		if star.z > 1.17:
			_light(c, position, Vector2(7.0, 9.0), Color(0.49, 0.74, 1.0, strength * 0.6))
			_light(c, position, Vector2(1.4, 6.0), Color(0.77, 0.93, 1.0, strength))
		_light(c, position, Vector2.ONE * star.z * 2.15, Color(0.84, 0.93, 1.0, strength))
	var flight: float = fposmod(t + 10.5, 16.0)
	if flight < 1.12 and night > 0.0:
		var head := Vector2(828.0, 28.0) + Vector2(-332.0, 112.0) * flight + look * 4.0
		var tail := head + Vector2(139.0, -47.0)
		var flash: float = night * sin(PI * flight / 1.12)
		_strip(c, tail, head, Vector2(0.0, 0.1), Vector2(0.0, 1.25),
				Color(0.31, 0.6, 1.0, 0.0), Color(0.83, 0.98, 1.0, flash))
		_light(c, head, Vector2(10.0, 8.0), Color(0.62, 0.89, 1.0, flash))


func _morning(c: CanvasItem, look: Vector2, opening: float, sunrise: float) -> void:
	var sun := Vector2(640.0, 538.0 - 252.0 * sunrise)
	_light(c, sun, Vector2(790.0, 571.0), Color(1.0, 0.49, 0.23, 0.87 * opening))
	_light(c, sun, Vector2(276.0, 233.0), Color(1.0, 0.79, 0.35, opening))
	_light(c, sun, Vector2(358.0, 14.0), Color(1.0, 0.93, 0.61, 0.53 * sunrise))
	c.draw_circle(sun, 33.0, Color(1.0, 0.97, 0.78, opening), true, -1.0, true)
	_light(c, sun, Vector2(71.0, 71.0), Color(1.0, 0.98, 0.79, opening))
	var origin := Vector2(-56.0, -78.0 + 14.0 * sunrise) + look * 7.0
	c.draw_texture_rect(DAWN, Rect2(origin, DAWN_SIZE), false, Color(Color.WHITE, opening))


func _mountains(c: CanvasItem, origin: Vector2, opening: float, sunrise: float) -> void:
	var tint := Color(0.54, 0.68, 0.9).lerp(Color(0.96, 0.79, 0.75, 0.91), sunrise)
	if opening < 0.0001:
		c.draw_texture_rect(RIDGE, Rect2(origin, RIDGE_SIZE), false, tint)
		return
	var cut: float = CENTER.x - origin.x
	var gap: float = 218.0 * opening
	var feather: float = 109.0 * opening
	var clear := Color(tint, 0.0)
	var left := origin - Vector2(gap, 0.0)
	var right := origin + Vector2(gap, 0.0)
	_ridge_panel(c, left, 0.0, cut - feather, tint, tint)
	_ridge_panel(c, left, cut - feather, cut, tint, clear)
	_ridge_panel(c, right, cut, cut + feather, clear, tint)
	_ridge_panel(c, right, cut + feather, RIDGE_SIZE.x, tint, tint)


func _ridge_panel(c: CanvasItem, origin: Vector2, start: float, end: float, left: Color, right: Color) -> void:
	var top := origin + Vector2(start, 0.0)
	var across := Vector2(end - start, 0.0)
	var down := Vector2(0.0, RIDGE_SIZE.y)
	var first: float = start / RIDGE_SIZE.x
	var last: float = end / RIDGE_SIZE.x
	c.draw_primitive(PackedVector2Array([top, top + across, top + across + down, top + down]),
			PackedColorArray([left, right, right, left]),
			PackedVector2Array([Vector2(first, 0.0), Vector2(last, 0.0), Vector2(last, 1.0), Vector2(first, 1.0)]),
			RIDGE)


func _wisteria(c: CanvasItem, t: float, look: Vector2, climb: float, sunrise: float) -> void:
	var shift := look * Vector2(19.0, 9.0)
	var tint := Color(0.82, 0.84, 1.0).lerp(Color(1.0, 0.91, 0.84), sunrise)
	var half := Vector2(-16.0, 0.0)
	for index in range(TASSELS.size()):
		var tassel: Vector2 = TASSELS[index]
		var phase: float = tassel.x * 0.17
		var wind: float = sin(t * 0.88 + phase) * 4.5 + sin(t * 1.49) * 1.7
		var root := Vector2(tassel.x, -12.0) + shift
		var end := root + Vector2(wind, tassel.y + 24.0)
		_strip(c, root, end, half, half, tint, tint, _flowers[index])
		_light(c, end, Vector2(18.0, 31.0), Color(0.64, 0.41, 1.0, 0.19))
	for fly: Vector4 in _fireflies:
		var clock: float = t * fly.z
		var point := Vector2(fly.x + 21.0 * sin(clock * 0.53 + fly.w),
				fposmod(fly.y - clock * 11.0, 792.0) - 36.0 + 5.0 * cos(clock + fly.w))
		point += shift * fly.z
		var flash: float = 0.54 + 0.46 * sin(1.7 * clock + fly.w)
		var light := GOLD if fly.w < 2.3 else Color(0.67, 0.59, 1.0)
		light = light.lerp(GOLD, sunrise)
		var strength: float = flash * (0.68 + 0.31 * climb)
		_light(c, point, Vector2.ONE * (6.0 + 6.0 * fly.z), Color(light, strength * 0.46))
		_light(c, point, Vector2.ONE * fly.z * 2.1, Color(light.lerp(PEARL, 0.46), strength))


func hero(c: CanvasItem, p: Vector2, t: float, dash: float, dir: Vector2, size: float) -> void:
	if size <= 0.0:
		return
	var jumping: bool = dash >= 0.0
	var flipped: bool = jumping and dir.x > 0.0
	var motion: Vector2 = dir if jumping and not dir.is_zero_approx() else Vector2.RIGHT
	var stride: float = maxf(0.0, sin(PI * clampf(dash, 0.0, 1.0)))
	var center := p
	var frame: int = int(fposmod(t * 7.5, 16.0))
	var anchor := Vector3(256.0, 276.5, 480.0)
	var texture: Texture2D
	if jumping:
		frame = clampi(int(dash * 16.0), 0, 15)
		anchor = JUMP_ANCHORS[frame]
		texture = JUMP[frame]
	else:
		center.y += (1.85 * sin(t * 2.16) + 0.42 * sin(t * 4.32)) * size
		texture = IDLE[frame]
	var feet := center + Vector2.DOWN * ((anchor.z - anchor.y) * PIXEL_SCALE * size)
	_light(c, center, Vector2(53.0, 82.0) * size, Color(0.13, 0.63, 0.94, 0.4 + 0.26 * stride))
	_light(c, center + Vector2(5.0, -27.0) * size, Vector2(32.0, 36.0) * size, Color(GOLD, 0.21))
	_cloud(c, feet, t, size, stride)
	if jumping:
		for step in range(2, 0, -1):
			var earlier: int = maxi(0, frame - step * 2)
			var echo: Vector2 = center - motion * (stride * size * 21.0 * step)
			_pose(c, JUMP[earlier], JUMP_ANCHORS[earlier], echo, size, flipped,
					Color(0.37, 0.89, 1.0, (0.35 - 0.1 * step) * stride))
	_silk(c, center - Vector2(0.0, 3.0) * size, -motion, t, size, stride)
	_pose(c, texture, anchor, center, size, flipped, Color(1.0, 0.99, 0.99))
	if stride > 0.01:
		_sweep(c, center, motion, dash, stride, size)
	_cloud_rim(c, feet, t, size, stride)


func _pose(c: CanvasItem, texture: Texture2D, anchor: Vector3, center: Vector2,
		size: float, flipped: bool, tint: Color) -> void:
	var scale: float = size * PIXEL_SCALE
	var across: float = -scale if flipped else scale
	var middle := center + Vector2(0.0, 256.0 - anchor.y) * scale
	var half := Vector2(0.0, 256.0 * scale)
	_strip(c, middle - Vector2(anchor.x * across, 0.0), middle + Vector2((512.0 - anchor.x) * across, 0.0),
			half, half, tint, tint, texture)


func _sweep(c: CanvasItem, center: Vector2, motion: Vector2, dash: float, stride: float, size: float) -> void:
	var turn: float = 1.0 if motion.x >= 0.0 else -1.0
	var angle: float = turn * (3.95 * dash - 1.18)
	var radial := motion.rotated(angle) * size
	var rotation: float = -turn * (0.9 + 1.65 * stride) / 16.0
	var edge: PackedVector2Array = PackedVector2Array()
	var filament: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var glows: PackedColorArray = PackedColorArray()
	for index in range(17):
		var along: float = index / 16.0
		var width: float = 4.0 * along * (1.0 - along)
		var radius: float = 43.0 + 9.0 * width
		edge.append(center + radial * radius)
		filament.append(center + radial * (radius - 6.0 * width))
		colors.append(Color(PEARL.lerp(CYAN, along), width * stride))
		glows.append(Color(GOLD, width * stride * 0.93))
		radial = radial.rotated(rotation)
	c.draw_polyline_colors(edge, colors, 2.2 * size, true)
	c.draw_polyline_colors(filament, glows, 1.15 * size, true)
	_light(c, edge[5], Vector2.ONE * 13.0 * size, Color(CYAN, stride * 0.54))


func _silk(c: CanvasItem, knot: Vector2, trail: Vector2, t: float, size: float, stride: float) -> void:
	var normal := Vector2(-trail.y, trail.x)
	if normal.y > 0.0:
		normal = -normal
	var previous := knot
	var edge := normal * (2.5 * size)
	var shade := Color(0.55, 0.07, 0.075)
	var phase: float = t * 3.9 + stride * 1.8
	for step in range(1, 16):
		var along: float = step / 15.0
		var wave: float = sin(9.4 * along - phase)
		var lift: float = along * (sin(phase * 0.43) * 6.0 + wave * (10.0 - 5.0 * stride) - 2.0)
		var point := knot + (trail * ((54.0 + 46.0 * stride) * along) + normal * lift) * size
		var width: float = (2.55 + 0.85 * wave) * (1.0 - 0.97 * along * along * along)
		var next_edge := normal * (width * size)
		var tint := Color(0.66, 0.065, 0.11).lerp(Color(1.0, 0.32, 0.18), 0.5 + 0.46 * wave)
		_strip(c, previous, point, edge, next_edge, shade, tint)
		c.draw_line(previous + edge, point + next_edge, Color(1.0, 0.63, 0.32, 0.76), 0.63 * size, true)
		previous = point
		edge = next_edge
		shade = tint


func _cloud(c: CanvasItem, feet: Vector2, t: float, size: float, stride: float) -> void:
	var root := feet + Vector2.DOWN * (2.0 * size)
	var density: float = 1.0 - 0.56 * stride
	_light(c, root, Vector2(74.0, 22.0) * size, Color(CYAN, 0.53 * density))
	_light(c, root, Vector2(48.0, 8.0) * size, Color(PEARL, 0.85 * density))
	for index in range(8):
		var phase: float = t * 1.62 + 2.3 * index
		var across: float = -32.0 + 9.0 * index + 3.0 * sin(phase)
		var billow := root + Vector2(across, 2.0 + 1.9 * cos(phase)) * size
		var height: float = 7.0 + 4.5 * sin(index * 4.1 + t * 0.83)
		_light(c, billow, Vector2(16.0, height) * size, Color(0.66, 0.94, 1.0, density * 0.87))
	for index in range(6):
		var rise: float = fposmod(t * 0.39 + index * 0.167, 1.0)
		var side: float = -1.0 if index % 2 != 0 else 1.0
		var offset := Vector2(side * (21.0 + 13.0 * sin(rise * PI + index)), -rise * 58.0)
		var glint := root + offset * size
		var pulse: float = sin(PI * rise) * density
		_light(c, glint, Vector2(4.0, 8.0) * size, Color(GOLD, 0.48 * pulse))
		c.draw_circle(glint, 1.08 * size, Color(PEARL, pulse), true, -1.0, true)


func _cloud_rim(c: CanvasItem, feet: Vector2, t: float, size: float, stride: float) -> void:
	var phase: float = t * 2.28
	var density: float = 1.0 - 0.45 * stride
	for layer in range(2):
		var side: float = -1.0 if layer == 0 else 1.0
		var roll: float = sin(phase + 3.1 * layer)
		var tint := CYAN if layer == 0 else GOLD
		var start := feet + Vector2(-side * 48.0, 5.0 + roll * 3.0) * size
		var control := feet + Vector2(side * 35.0, 14.0 + 4.0 * roll) * size
		var top := feet + Vector2(side * 31.0, -16.0 + 5.0 * roll) * size
		var end := feet + Vector2(side * 22.0, -4.0 - 2.0 * roll) * size
		var points: PackedVector2Array = PackedVector2Array()
		for step in range(17):
			points.append(start.bezier_interpolate(control, top, end, step / 16.0))
		c.draw_polyline(points, Color(tint, 0.19 * density), 3.7 * size, true)
		c.draw_polyline(points, Color(tint.lerp(PEARL, 0.42), 0.85 * density), 1.05 * size, true)
		var spark := start.bezier_interpolate(control, top, end, 0.46 + 0.34 * roll)
		_light(c, spark, Vector2(9.0, 4.0) * size, Color(PEARL, density))
	_light(c, feet + Vector2.DOWN * size, Vector2(31.0, 3.6) * size, Color(PEARL, density))


func slash(c: CanvasItem, a: Vector2, b: Vector2, fraction: float, age: float) -> void:
	var distance: float = a.distance_to(b)
	var reached: float = distance * clampf(fraction, 0.0, 1.0)
	if reached < 0.5 or age >= 0.62 or age < 0.0:
		return
	var axis := (b - a) / distance
	var normal := Vector2(-axis.y, axis.x)
	var tip := a + axis * reached
	var decay: float = smoothstep(0.23, 0.62, age)
	var strength: float = 1.0 - decay
	var heat: float = 1.0 - smoothstep(0.21, 0.39, age)
	var breadth: float = minf(reached * 0.093, 7.5) * (0.45 + 0.55 * strength)
	var haze := Color(0.13, 0.79, 1.0, strength * 0.48)
	_strip(c, a, tip, normal * 23.0, normal * 23.0, haze, haze, _halo)
	c.draw_line(a, tip, Color(CYAN, 0.22 * strength), breadth * 1.65, true)
	c.draw_line(a, tip, Color(PEARL, 0.88 * strength), 1.0 + 1.65 * heat, true)
	var last := a
	var previous_width: float = 0.018
	for step in range(1, 11):
		var along: float = step / 10.0
		var width: float = 0.018 + 4.0 * along * (1.0 - along)
		var point := a + axis * (along * reached)
		var outer := normal * (breadth * (0.78 + 1.35 * decay))
		var edge := normal * (0.44 * breadth)
		var tint := Color(CYAN.lerp(PEARL, along), 0.74 * strength)
		_strip(c, last + outer * previous_width, point + outer * width,
				edge * previous_width, edge * width, tint, tint)
		var gold_edge := normal * (1.1 * strength)
		_strip(c, last - outer * previous_width, point - outer * width,
				gold_edge * previous_width, gold_edge * width, Color(GOLD, strength), Color(PEARL, strength))
		last = point
		previous_width = width
	if heat > 0.0:
		_light(c, tip, Vector2.ONE * 24.0, Color(CYAN, 0.67 * heat))
		_light(c, tip, Vector2.ONE * 9.0, Color(PEARL, heat))
	_sparks(c, a, axis, normal, distance, reached, age)


func _sparks(c: CanvasItem, start: Vector2, axis: Vector2, normal: Vector2,
		distance: float, reached: float, age: float) -> void:
	var count: int = clampi(int(distance / 27.0), 2, 13)
	for index in range(count):
		var along: float = (index + 0.45) / count
		var travel: float = along * distance
		if travel > reached:
			break
		var life: float = clampf((age - 0.23 * along) / 0.39, 0.0, 1.0)
		if life >= 1.0:
			continue
		var side: float = -1.0 if index % 2 == 0 else 1.0
		var distance_out: float = 17.0 + 5.0 * ((index * 7) % 5)
		var drift := normal * (side * distance_out) - axis * minf(travel, 15.0)
		var head := start + axis * travel + drift * (life * (2.0 - life))
		var tint := GOLD if index % 3 != 0 else CYAN
		c.draw_line(head - drift * minf(0.16, life), head, Color(tint, 1.0 - life), 1.35, true)
		_light(c, head, Vector2.ONE * 4.5, Color(tint, 0.8 * (1.0 - life)))
