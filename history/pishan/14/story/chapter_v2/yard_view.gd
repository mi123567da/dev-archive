extends RefCounted

const YARD = preload("res://assets/map/west-forge/forge_yard.gd")
const DISTANT: Texture2D = preload("res://assets/map/districts_v2/east-golden-far.png")
const RIDGE: Texture2D = preload("res://assets/map/districts_v2/west-forge-far.png")
const MIST: Texture2D = preload("res://assets/map/foothill-courtyard/silver-mist.png")
const PLATE_WIDTH: float = 2304.0
const YARD_WIDTH: float = 3000.0
const EARTH_SCALE: float = 0.75
const EARTH_BOTTOM: float = 710.0
const INK: Color = Color("20343e")
const GOLD: Color = Color("ffd495")
const WOOD: Color = Color("27282a")
const DEEP: Color = Color("17232b")
const ZENITH: Color = Color("223647")

var _sky: GradientTexture2D
var _shade: GradientTexture2D
var _bloom: GradientTexture2D
var _deck: PackedVector2Array = PackedVector2Array()
var _tiles: PackedVector2Array = PackedVector2Array()
var _rail: PackedVector2Array = PackedVector2Array()
var _posts: PackedVector2Array = PackedVector2Array()
var _braces: PackedVector2Array = PackedVector2Array()
var _pavilion: PackedVector2Array = PackedVector2Array([
	Vector2(-48, -44), Vector2(-38, -40), Vector2(-24, -42), Vector2(-9, -51),
	Vector2(0, -59), Vector2(9, -51), Vector2(24, -43), Vector2(38, -41),
	Vector2(48, -45), Vector2(42, -37), Vector2(27, -33), Vector2(0, -32),
	Vector2(-27, -33), Vector2(-42, -37)
])
var _eave: PackedVector2Array = PackedVector2Array([
	Vector2(-104, -62), Vector2(-45, -57), Vector2(8, -39), Vector2(64, -28),
	Vector2(117, -24), Vector2(166, -25), Vector2(198, -31), Vector2(226, -43),
	Vector2(217, -29), Vector2(194, -16), Vector2(158, -7), Vector2(96, -2),
	Vector2(18, 0), Vector2(-104, 0)
])
var _lip: PackedVector2Array = PackedVector2Array([
	Vector2(-104, -14), Vector2(11, -10), Vector2(95, -9), Vector2(157, -13),
	Vector2(194, -21), Vector2(213, -31), Vector2(225, -42)
])


func _init() -> void:
	_sky = _ramp(PackedFloat32Array([0.0, 0.29, 0.43, 0.55, 0.64, 1.0]), PackedColorArray([
		ZENITH, Color("425e70"), Color("839797"), Color("e4b88e"), Color("ffdc9f"), INK
	]))
	_shade = _ramp(PackedFloat32Array([0.0, 0.24, 0.40, 0.67, 1.0]), PackedColorArray([
		Color(INK, 0.0), Color(INK, 0.18), Color(INK, 0.76), Color(INK, 0.68), DEEP
	]))
	_bloom = _ramp(PackedFloat32Array([0.0, 0.17, 0.43, 0.74, 1.0]), PackedColorArray([
		Color.WHITE, Color(Color.WHITE, 0.75), Color(Color.WHITE, 0.34),
		Color(Color.WHITE, 0.07), Color(Color.WHITE, 0.0)
	]), true)
	for index in range(17):
		var along: float = float(index) / 16.0
		var foot: Vector2 = Vector2(index * 27, 3.0 * along - 9.0 * sin(PI * along))
		_deck.append(foot)
		_rail.append(foot + Vector2(0, -7))
		_tiles.append(foot + Vector2(0, -25))
		_posts.append(foot)
		_posts.append(foot + Vector2(0, -24))
		if index % 4 == 2:
			_braces.append(foot + Vector2(-23, 1))
			_braces.append(foot + Vector2(0, 21))
			_braces.append(foot + Vector2(23, 1))
			_braces.append(foot + Vector2(0, 21))
			_braces.append(foot)
			_braces.append(foot + Vector2(0, 62))


func _ramp(stops: PackedFloat32Array, colors: PackedColorArray, radial: bool = false) -> GradientTexture2D:
	var gradient: Gradient = Gradient.new()
	gradient.colors = colors
	gradient.offsets = stops
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.width = 256 if radial else 2
	texture.height = 256 if radial else 512
	texture.fill = GradientTexture2D.FILL_RADIAL if radial else GradientTexture2D.FILL_LINEAR
	texture.fill_from = Vector2(0.5, 0.5) if radial else Vector2.ZERO
	texture.fill_to = Vector2(1.0, 0.5) if radial else Vector2.DOWN
	texture.gradient = gradient
	return texture


func paint(c: Node2D, t: float) -> void:
	var view: Rect2 = c.get_global_transform_with_canvas().affine_inverse() * c.get_viewport_rect()
	var travel: float = clampf(view.get_center().x, 640.0, 2360.0) - 1500.0
	view = view.grow(16.0)
	var ridge_x: float = 1500.0 + travel * 0.70
	var sun: Vector2 = Vector2(1536.0 + travel * 0.86, 83.0)
	var sky_top: float = minf(-512.0, view.position.y)
	c.draw_rect(Rect2(view.position.x, sky_top, view.size.x, 520.0 - sky_top), ZENITH)
	c.draw_texture_rect(_sky, Rect2(view.position.x, -512, view.size.x, 1032), false)
	_light(c, sun, Vector2(1080, 548), Color(GOLD, 0.64))
	_light(c, sun, Vector2(218, 218), Color(1.0, 0.87, 0.58, 0.91))
	c.draw_circle(sun, 28.0, Color(1.0, 0.96, 0.81), true, -1.0, true)
	_wisp(c, sun + Vector2(67.0 * sin(t * 0.055), 12), Vector2(465, 38), 0.64)
	_panorama(c, view, DISTANT, 1500.0 + travel * 0.82, -460.0, Color(0.95, 0.98, 0.94, 0.48))
	_light(c, sun + Vector2(22, 87), Vector2(826, 180), Color(GOLD, 0.39))
	_panorama(c, view, RIDGE, ridge_x, -372.0, Color(0.94, 0.99, 0.94, 0.98))
	_wisp(c, Vector2(ridge_x - 485.0 + 55.0 * sin(t * 0.064), 168), Vector2(966, 128), 0.51)
	_wisp(c, Vector2(ridge_x + 478.0 + 39.0 * sin(t * 0.08), 131), Vector2(722, 83), 0.45)
	_gallery(c, Vector2(ridge_x - 174.0, 205.0))
	_wisp(c, Vector2(ridge_x + 76.0 * sin(t * 0.073), 238), Vector2(986, 137), 0.93)
	_light(c, sun + Vector2(-48, 140), Vector2(620, 144), Color(GOLD, 0.23))
	c.draw_texture_rect(_shade, Rect2(view.position.x, 116, view.size.x, 404), false)
	if view.position.x < 1370.0 and view.end.x > 748.0:
		_furnace_air(c, t)
	if view.position.x < 226.0:
		_wing(c, 0.0, 1.0, 232.0, -view.position.x)
	if view.end.x > YARD_WIDTH - 226.0:
		_wing(c, YARD_WIDTH, -1.0, 252.0, view.end.x - YARD_WIDTH)
	_ground(c, view)


func _panorama(canvas: Node2D, view: Rect2, image: Texture2D, center: float, top: float, tint: Color) -> void:
	var left: float = center - PLATE_WIDTH * 0.5
	var first: int = floori((view.position.x - left) / PLATE_WIDTH)
	var limit: int = ceili((view.end.x - left) / PLATE_WIDTH)
	for index in range(first, limit):
		var flipped: bool = index % 2 != 0
		var start: float = left + PLATE_WIDTH * (index + 1 if flipped else index)
		canvas.draw_set_transform(Vector2(start, top), 0.0, Vector2(-1.0 if flipped else 1.0, 1.0))
		canvas.draw_texture_rect(image, Rect2(0, 0, PLATE_WIDTH, 1088), false, tint)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)


func _light(canvas: Node2D, center: Vector2, size: Vector2, tint: Color) -> void:
	canvas.draw_texture_rect(_bloom, Rect2(center - size * 0.5, size), false, tint)


func _wisp(canvas: Node2D, center: Vector2, size: Vector2, opacity: float) -> void:
	canvas.draw_texture_rect(MIST, Rect2(center - size * 0.5, size), false, Color(1.0, 0.98, 0.89, opacity))


func _gallery(canvas: Node2D, origin: Vector2) -> void:
	canvas.draw_set_transform(origin, 0.0)
	canvas.draw_multiline(_braces, Color(INK, 0.56), 3.0)
	canvas.draw_multiline(_posts, Color(INK, 0.71), 2.0)
	canvas.draw_polyline(_rail, Color(INK, 0.72), 1.5, true)
	canvas.draw_polyline(_deck, Color(INK, 0.80), 5.0, true)
	canvas.draw_polyline(_tiles, Color(INK, 0.85), 8.0, true)
	canvas.draw_polyline(_tiles, Color(GOLD, 0.47), 1.2, true)
	for index in range(2):
		var scale_factor: float = 1.0 if index == 0 else 0.72
		var base: Vector2 = origin + (_deck[0] if index == 0 else _deck[16])
		canvas.draw_set_transform(base, 0.0, Vector2.ONE * scale_factor)
		canvas.draw_rect(Rect2(-29, -2, 58, 7), Color(INK, 0.85))
		for pillar in range(-2, 3):
			canvas.draw_rect(Rect2(pillar * 12 - 1.5, -36, 3, 35), Color(INK, 0.78))
		canvas.draw_colored_polygon(_pavilion, Color(INK, 0.88))
		canvas.draw_line(Vector2(0, -66), Vector2(0, -54), INK, 2.0, true)
		canvas.draw_line(Vector2(-27, -34), Vector2(26, -34), Color(GOLD, 0.51), 1.3, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)


func _furnace_air(canvas: Node2D, time: float) -> void:
	var pulse: float = 0.04 * sin(time * 3.3) + 0.02 * sin(time * 7.7)
	_light(canvas, Vector2(991, 406), Vector2(450, 192), Color(1.0, 0.46, 0.15, 0.42 + pulse))
	for index in range(11):
		var age: float = fposmod(time * 0.137 + float(index) / 11.0, 1.0)
		var wind: float = 122.0 * smoothstep(0.0, 0.58, age) - 168.0 * smoothstep(0.59, 1.0, age)
		var curl: float = (8.0 + 25.0 * age) * sin(time * 1.28 - age * 14.0)
		var center: Vector2 = Vector2(986.0 + wind + curl, 378.0 - age * 340.0)
		var size: Vector2 = Vector2(69.0 + 227.0 * age * age, 90.0 + 85.0 * age)
		var opacity: float = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.54, 1.0, age))
		canvas.draw_texture_rect(MIST, Rect2(center - size * 0.5, size), false, Color(0.32, 0.30, 0.29, opacity))
	for index in range(14):
		var seed_angle: float = float(index) * 2.4
		var life: float = fposmod(time * (0.28 + 0.045 * cos(seed_angle)) + index * 0.618, 1.0)
		var rise: float = 211.0 + 48.0 * sin(seed_angle)
		var drift: float = 107.0 * smoothstep(0.0, 0.68, life) + 42.0 * sin(seed_angle + life * 5.0)
		var spark: Vector2 = Vector2(992.0 + drift, 398.0 - life * rise)
		var fade: float = sin(PI * life) * (1.0 - smoothstep(0.66, 1.0, life))
		fade *= maxf(smoothstep(1068.0, 1090.0, spark.x), smoothstep(17.0, 38.0, absf(spark.y - 299.0)))
		_light(canvas, spark, Vector2(15, 15), Color(1.0, 0.49, 0.13, 0.40 * fade))
		canvas.draw_line(spark, spark + Vector2(sin(seed_angle), 2.6), Color(GOLD, 0.89 * fade), 1.5, true)


func _wing(canvas: Node2D, edge: float, facing: float, top: float, outside: float) -> void:
	var extent: float = 256.0 * maxf(1.0, ceilf(outside / 256.0))
	var height: float = YARD.FLOOR_TOP - top
	canvas.draw_set_transform(Vector2(edge, top), 0.0, Vector2(facing, 1.0))
	YARD.tile(canvas, YARD.BRICK, Rect2(-extent, 0, extent, height), 1.0, YARD.SOOT)
	canvas.draw_rect(Rect2(-extent, -62, extent - 103, 63), WOOD)
	canvas.draw_rect(Rect2(-extent, 0, extent, height), Color(DEEP, 0.36))
	YARD.tile(canvas, YARD.POST, Rect2(-24, -3, 44, height + 3), 1.0)
	canvas.draw_line(Vector2(18, 1), Vector2(18, height), Color(GOLD, 0.35), 2.0)
	canvas.draw_line(Vector2(10, 74), Vector2(90, 0), WOOD, 16.0, true)
	canvas.draw_line(Vector2(21, 68), Vector2(91, 3), Color(GOLD, 0.26), 2.0, true)
	canvas.draw_texture_rect(YARD.BEAM, Rect2(-222, -8, 384, 28), false)
	canvas.draw_rect(Rect2(-29, 63, 54, 12), WOOD)
	canvas.draw_rect(Rect2(-26, height - 43, 52, 43), DEEP)
	canvas.draw_colored_polygon(_eave, INK)
	canvas.draw_polyline(_lip, Color(GOLD, 0.56), 2.4, true)
	canvas.draw_line(Vector2(111, 4), Vector2(111, 39), WOOD, 2.0)
	canvas.draw_arc(Vector2(111, 44), 7.0, PI, TAU, 12, WOOD, 6.0, true)
	canvas.draw_line(Vector2(102, 45), Vector2(120, 45), Color(GOLD, 0.8), 2.0)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)


func _ground(canvas: Node2D, view: Rect2) -> void:
	var step: Vector2 = YARD.EARTH.get_size() * EARTH_SCALE
	var start: float = floorf(view.position.x / step.x) * step.x
	var top: float = YARD.FLOOR_TOP
	var width: float = view.end.x - start
	var depth: float = maxf(EARTH_BOTTOM, view.end.y) - top
	canvas.draw_rect(Rect2(start, top, width, depth), DEEP)
	if view.end.y > EARTH_BOTTOM:
		var base: float = top + step.y
		YARD.tile(canvas, YARD.EARTH, Rect2(start, base, width, 936.0 - base), EARTH_SCALE, YARD.GROUND)
	if start < 0.0:
		YARD.tile(canvas, YARD.EARTH, Rect2(start, top, -start, EARTH_BOTTOM - top), EARTH_SCALE, YARD.GROUND)
		canvas.draw_rect(Rect2(start, top, -start, depth), Color(DEEP, 0.55))
	if view.end.x > YARD_WIDTH:
		var last_tile: float = floorf(YARD_WIDTH / step.x) * step.x
		YARD.tile(canvas, YARD.EARTH, Rect2(last_tile, top, view.end.x - last_tile, EARTH_BOTTOM - top), EARTH_SCALE, YARD.GROUND)
		canvas.draw_rect(Rect2(YARD_WIDTH, top, view.end.x - YARD_WIDTH, depth), Color(DEEP, 0.55))
	if view.end.y > EARTH_BOTTOM:
		canvas.draw_texture_rect(_shade, Rect2(start, EARTH_BOTTOM, width, 936.0 - EARTH_BOTTOM), false)
