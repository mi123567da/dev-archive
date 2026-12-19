extends Control

const FRAME: Vector2 = Vector2(1280, 720)
const MOON: Vector2 = Vector2(982, 150)
const HAND: Vector2 = Vector2(867, 473)
const STEP: float = 1.0 / 30.0
const WHITE_UV: Vector2 = Vector2(0.5, 0.5)
const INK: Color = Color("071e27")
const GOLD: Color = Color("ffda88")
const IVORY: Color = Color("fff4cd")

var dawn: bool = false:
	set(value):
		if dawn == value:
			return
		dawn = value
		_dirty = true
		if is_node_ready():
			_sync()

var _art: Node2D
var _high_cloud: MeshInstance2D
var _valley_cloud: MeshInstance2D
var _lantern: MeshInstance2D
var _flame: MeshInstance2D
var _flock: Array[MeshInstance2D] = []
var _silk: Node2D
var _glints: Node2D
var _current: PackedVector2Array = PackedVector2Array()
var _bloom: ImageTexture
var _paper: ImageTexture
var _dirty: bool = true
var _time: float = 0.0
var _pending: float = 0.0
var _random: RandomNumberGenerator = RandomNumberGenerator.new()
var _vertices: PackedVector2Array = PackedVector2Array()
var _pigments: PackedColorArray = PackedColorArray()
var _uvs: PackedVector2Array = PackedVector2Array()
var _indices: PackedInt32Array = PackedInt32Array()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	visibility_changed.connect(_sync)
	resized.connect(_sync)
	_sync()


func _sync() -> void:
	var active: bool = is_visible_in_tree() and size.x > 0.0 and size.y > 0.0
	set_process(active)
	if not active:
		return
	if _dirty:
		_compose()
	var fit: float = minf(size.x / FRAME.x, size.y / FRAME.y)
	var spare: Vector2 = size - FRAME * fit
	_art.scale = Vector2.ONE * fit
	_art.position = Vector2(spare.x - minf(spare.x * 0.29, 460.0 * fit), spare.y * 0.5)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)


func _compose() -> void:
	_dirty = false
	if _bloom == null:
		_make_textures()
	if _art != null:
		_art.hide()
		_art.queue_free()
	_flock.clear()
	_art = Node2D.new()
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_art)
	_random.seed = 40721
	_sky()
	_bake()
	_moon_clouds()
	_high_cloud = _bake()
	_birds()
	_mountains()
	_falls()
	_bake()
	_sea_of_clouds()
	_valley_cloud = _bake()
	_river()
	_hamlet()
	_banks()
	_bake()
	_glints = Node2D.new()
	_glints.draw.connect(_draw_glints)
	_art.add_child(_glints)
	_pine()
	_ledge()
	_bake()
	_silk = Node2D.new()
	_silk.draw.connect(_draw_silk)
	_art.add_child(_silk)
	_boy()
	_bake()
	_lamp()
	_shade()
	_bake()
	var grain: Sprite2D = Sprite2D.new()
	grain.texture = _paper
	grain.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	grain.centered = false
	grain.position = Vector2(-2048, -512)
	grain.region_enabled = true
	grain.region_rect = Rect2(0, 0, 4096, 2048)
	_art.add_child(grain)
	_animate()


func _process(delta: float) -> void:
	var elapsed: float = minf(delta, 0.1)
	_time += elapsed
	_pending += elapsed
	if _pending < STEP:
		return
	_pending = fmod(_pending, STEP)
	_animate()


func _animate() -> void:
	_high_cloud.position = Vector2(24.0 * sin(_time * 0.093), 2.0 * sin(_time * 0.21))
	_valley_cloud.position = Vector2(-19.0 * sin(_time * 0.15), 2.5 * sin(_time * 0.27))
	for index in _flock.size():
		var bird: MeshInstance2D = _flock[index]
		var phase: float = _time * 0.16 + index * 0.32 + (0.86 if index < 4 else 2.51)
		var across: float = cos(phase) * (107.0 + 13.0 * (index % 3))
		var rise: float = sin(phase) * (49.0 - 6.0 * (index % 2)) - across * 0.34
		var center: Vector2 = MOON + Vector2(across, rise + 3.5 * sin(_time + 4.0 * index))
		var span: float = 0.65 + 0.18 * sin(phase) + 0.13 * cos(index * 5.0)
		var flap: float = sin(_time * 4.5 + index * 8.0)
		var wing: float = 0.72 + 0.39 * flap + 0.18 * sin(_time * 2.0 + index)
		var heading: Vector2 = Vector2(-sin(phase), cos(phase) * 0.42 + sin(phase) * 0.24)
		var wings: Vector2 = heading.orthogonal().normalized() * wing
		bird.transform = Transform2D(heading * span, wings * span, center)
	_lantern.rotation = 0.063 * sin(_time * 1.86) + 0.019 * sin(_time * 3.13)
	_flame.modulate.a = 0.85 + 0.08 * sin(_time * 3.3) + 0.06 * sin(_time * 6.1)
	_silk.queue_redraw()
	_glints.queue_redraw()


func _make_textures() -> void:
	const SIDE: int = 128
	var light: PackedByteArray = PackedByteArray()
	light.resize(SIDE * SIDE * 4)
	light.fill(255)
	var fiber: PackedByteArray = light.duplicate()
	_random.seed = 1193
	for row in SIDE:
		for column in SIDE:
			var offset: int = (row * SIDE + column) * 4
			var radius: Vector2 = (Vector2(column, row) + Vector2.ONE * 0.5) * (2.0 / SIDE) - Vector2.ONE
			light[offset + 3] = roundi(255.0 * pow(maxf(0.0, 1.0 - radius.length_squared()), 3.4))
			var value: int = 255 if _random.randf() < 0.37 else 0
			fiber[offset] = value
			fiber[offset + 1] = value
			fiber[offset + 2] = value
			fiber[offset + 3] = _random.randi_range(0, 13)
	_bloom = ImageTexture.create_from_image(Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBA8, light))
	_paper = ImageTexture.create_from_image(Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBA8, fiber))


func _bake(pivot: Vector2 = Vector2.ZERO, carrier: Node2D = null) -> MeshInstance2D:
	if pivot != Vector2.ZERO:
		for index in _vertices.size():
			_vertices[index] -= pivot
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_COLOR] = _pigments
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	var surface: ArrayMesh = ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sheet: MeshInstance2D = MeshInstance2D.new()
	sheet.mesh = surface
	sheet.texture = _bloom
	if carrier == null:
		sheet.position = pivot
		_art.add_child(sheet)
	else:
		carrier.add_child(sheet)
	_vertices = PackedVector2Array()
	_pigments = PackedColorArray()
	_uvs = PackedVector2Array()
	_indices = PackedInt32Array()
	return sheet


func _tone(night: String, morning: String, opacity: float = 1.0) -> Color:
	return Color(morning if dawn else night, opacity)


func _vertex(point: Vector2, pigment: Color, uv: Vector2 = WHITE_UV) -> void:
	_vertices.append(point)
	_pigments.append(pigment)
	_uvs.append(uv)


func _join() -> void:
	var start: int = _vertices.size() - 4
	_indices.append(start)
	_indices.append(start + 1)
	_indices.append(start + 2)
	_indices.append(start + 2)
	_indices.append(start + 1)
	_indices.append(start + 3)


func _band(left: float, top: float, right: float, bottom: float, upper: Color, lower: Color) -> void:
	_vertex(Vector2(left, top), upper)
	_vertex(Vector2(left, bottom), lower)
	_vertex(Vector2(right, top), upper)
	_vertex(Vector2(right, bottom), lower)
	_join()


func _glow(center: Vector2, wide: float, tall: float, tint: Color) -> void:
	_vertex(center + Vector2(-wide, -tall), tint, Vector2.ZERO)
	_vertex(center + Vector2(-wide, tall), tint, Vector2.DOWN)
	_vertex(center + Vector2(wide, -tall), tint, Vector2.RIGHT)
	_vertex(center + Vector2(wide, tall), tint, Vector2.ONE)
	_join()


func _oval(center: Vector2, wide: float, tall: float, tint: Color, sides: int = 9) -> void:
	var start: int = _vertices.size()
	for index in sides:
		var angle: float = TAU * index / sides
		_vertex(center + Vector2(cos(angle) * wide, sin(angle) * tall), tint)
		if index >= 2:
			_indices.append(start)
			_indices.append(start + index - 1)
			_indices.append(start + index)


func _points(coords: Array) -> PackedVector2Array:
	var path: PackedVector2Array = PackedVector2Array()
	for index in range(0, coords.size(), 2):
		path.append(Vector2(float(coords[index]), float(coords[index + 1])))
	return path


func _curve(coords: Array, steps: int = 5) -> PackedVector2Array:
	var path: PackedVector2Array = _points(coords)
	var result: PackedVector2Array = PackedVector2Array()
	for index in path.size() - 1:
		for step in steps:
			result.append(path[index].cubic_interpolate(path[index + 1], path[maxi(0, index - 1)],
					path[mini(path.size() - 1, index + 2)], float(step) / steps))
	result.append(path[-1])
	return result


func _shape(coords: Array, tint: Color, base: Color = Color.TRANSPARENT) -> void:
	var path: PackedVector2Array = _points(coords)
	var triangles: PackedInt32Array = Geometry2D.triangulate_polygon(path)
	var start: int = _vertices.size()
	var upper: float = path[0].y
	var lower: float = upper
	for point in path:
		upper = minf(upper, point.y)
		lower = maxf(lower, point.y)
	for point in path:
		var amount: float = (point.y - upper) / maxf(0.01, lower - upper)
		_vertex(point, tint if base == Color.TRANSPARENT else tint.lerp(base, amount))
	for index in triangles:
		_indices.append(start + index)


func _brush(path: PackedVector2Array, tint: Color, width: float, tip: float = 0.0) -> void:
	for index in path.size():
		var tangent: Vector2 = path[mini(path.size() - 1, index + 1)] - path[maxi(0, index - 1)]
		var amount: float = float(index) / (path.size() - 1)
		var half_width: Vector2 = tangent.orthogonal().normalized() * (0.5 * lerpf(width, tip, amount))
		_vertex(path[index] - half_width, tint)
		_vertex(path[index] + half_width, tint)
		if index > 0:
			_join()


func _stroke(coords: Array, tint: Color, width: float, tip: float = 0.0) -> void:
	_brush(_curve(coords), tint, width, tip)


func _mark(start: Vector2, end: Vector2, tint: Color, width: float) -> void:
	var side: Vector2 = (end - start).orthogonal().normalized() * (width * 0.5)
	_vertex(start - side, tint)
	_vertex(start + side, tint)
	_vertex(end, tint)
	var count: int = _vertices.size()
	_indices.append(count - 3)
	_indices.append(count - 2)
	_indices.append(count - 1)


func _sky() -> void:
	var zenith: Color = _tone("041827", "203d4a")
	var blue: Color = _tone("105265", "bf8264")
	var jade: Color = _tone("60a6a0", "ffc881")
	var pearl: Color = _tone("c9dcc1", "fff1c2")
	_band(-2048, -512, 2048, -72, INK, zenith)
	_band(-2048, -72, 2048, 157, zenith, blue)
	_band(-2048, 157, 2048, 325, blue, jade)
	_band(-2048, 325, 2048, 464, jade, pearl)
	_band(-2048, 464, 2048, 1536, pearl, INK)
	_glow(Vector2(742, 152), 520, 372, _tone("079993", "ffc677", 0.29))
	_glow(Vector2(1260, 9), 462, 435, _tone("020f25", "614254", 0.52))
	_glow(MOON, 497, 473, _tone("97e0cc", "ffce72", 0.64))
	_glow(MOON, 249, 248, _tone("ffe7a1", "ffeb83", 0.61))
	for index in 170:
		var point: Vector2 = Vector2(_random.randf_range(470, 1610), _random.randf_range(-154, 260))
		var spark: float = _random.randf_range(0.42, 1.32)
		var light: Color = Color(IVORY, _random.randf_range(0.2, 0.82) * (0.45 if dawn else 1.0))
		_mark(point, point + Vector2(spark, -spark * 1.2), light, spark)
		if index % 13 == 0:
			_glow(point, 8, 8, Color(light, light.a * 0.4))
			_mark(point, point + Vector2(0, -3.5), light, 1.0)
			_mark(point, point + Vector2(0, 3.5), light, 1.0)
	_arc(112, -2.82, -0.71, Color(IVORY, 0.33), 0.9)
	_arc(109, -1.21, 0.75, Color(GOLD, 0.37), 0.7)
	_arc(86, 0.25, 4.85, Color(IVORY, 0.51), 1.1)
	_glow(MOON, 131, 131, Color("fff3bd", 0.95))
	_oval(MOON, 75, 75, _tone("fce6a8", "ffdb66"), 120)
	_oval(MOON + Vector2(0, -0.9), 73.6, 73.6, _tone("fff7d7", "ffed9e"), 120)
	_glow(MOON + Vector2(-13, -26), 89, 71, Color("fffff6", 0.98))
	for index in 66:
		var angle: float = _random.randf_range(-0.46, 2.9)
		var point: Vector2 = MOON + Vector2.from_angle(angle) * _random.randf_range(47, 70)
		_glow(point, _random.randf_range(4, 20), _random.randf_range(2, 11), _tone("ce9854", "ffaf32", 0.108))
	for index in 120:
		var point: Vector2 = MOON + Vector2.from_angle(_random.randf() * TAU) * _random.randf_range(73, 91)
		_mark(point, point + Vector2(_random.randf_range(0.5, 2.7), -0.4), Color(GOLD, 0.74), 1.25)


func _arc(radius: float, start: float, end: float, tint: Color, width: float) -> void:
	var path: PackedVector2Array = PackedVector2Array()
	for index in 78:
		path.append(MOON + Vector2.from_angle(lerpf(start, end, index / 77.0)) * radius)
	_brush(path, tint, width, 0.25)


func _wisp(coords: Array, depth: float, tint: Color) -> void:
	var path: PackedVector2Array = _curve(coords, 8)
	for side: float in [-0.34, 1.0]:
		for index in path.size():
			var amount: float = float(index) / (path.size() - 1)
			var taper: float = sin(PI * amount)
			var height: float = taper * depth * (1.0 + 0.17 * sin(amount * 15.0))
			var point: Vector2 = path[index]
			_vertex(point, Color(tint, tint.a * taper))
			_vertex(point + Vector2(0, height * side), Color(tint, 0.0))
			if index > 0:
				_join()
	_brush(path, Color(tint, tint.a * 0.72), 1.3, 0.16)


func _moon_clouds() -> void:
	var pale: Color = _tone("e7f1cf", "fff6cb", 0.44)
	var blue: Color = _tone("65acac", "efa360", 0.5)
	_wisp([522,118, 629,105, 718,107, 792,95, 878,94], 13, Color(pale, 0.15))
	_wisp([694,124, 758,119, 815,109, 879,110, 938,108], 7, Color(pale, 0.28))
	_wisp([1115,82, 1190,74, 1262,75, 1334,64, 1402,63], 15, Color(pale, 0.25))
	_glow(Vector2(1108, 174), 202, 26, blue)
	_wisp([943,179, 1011,175, 1070,164, 1139,163, 1203,151], 13, pale)
	_wisp([992,185, 1071,174, 1150,173, 1302,135], 14, blue)
	_stroke([1147,170, 1098,171, 1033,179, 951,182], Color(IVORY, 0.77), 1.9)
	_glow(Vector2(885, 207), 219, 29, blue)
	_wisp([689,211, 785,202, 901,197, 954,202, 1035,204], 16, blue)
	_wisp([751,210, 868,208, 913,213, 984,214], 8, pale)
	_stroke([814,205, 870,204, 938,209, 1028,208], Color(IVORY, 0.88), 2.2)


func _birds() -> void:
	for index in 7:
		var tint: Color = _tone("102d32", "5b3430")
		_shape([-11,2, -5,0, -8,-4, -13,-10, -6,-7, -1,-2, 4,-7, 11,-9,
				6,-5, 3,-1, 7,-2, 10,-1, 6,0, 2,2, -4,2, -9,5, -7,2], tint)
		_mark(Vector2(2, -2), Vector2(11, -9), Color(IVORY, 0.75), 0.78)
		_flock.append(_bake())


func _ridge(coords: Array, bottom: float, peak: Color, foot: Color, rough: float, relief: float = 0.0) -> void:
	var knots: PackedVector2Array = _points(coords)
	var edge: PackedVector2Array = PackedVector2Array()
	var highest: float = bottom
	for index in knots.size() - 1:
		var start: Vector2 = knots[index]
		var end: Vector2 = knots[index + 1]
		var steps: int = maxi(1, ceili(start.distance_to(end) / 3.6))
		for step in steps:
			var amount: float = float(step) / steps
			var point: Vector2 = start.lerp(end, amount)
			var rounded: Vector2 = start.cubic_interpolate(end, knots[maxi(0, index - 1)],
					knots[mini(knots.size() - 1, index + 2)], amount)
			point.y = lerpf(point.y, rounded.y, 0.67)
			var grain: float = sin(point.x * 0.29 + point.y * 0.13) + _random.randf_range(-1.0, 1.0)
			point.y = minf(bottom, point.y + rough * grain * sin(amount * PI))
			highest = minf(highest, point.y)
			edge.append(point)
	edge.append(knots[-1])
	for index in edge.size():
		var point: Vector2 = edge[index]
		var fade: float = smoothstep(highest, bottom, point.y) * 0.88
		_vertex(point, peak.lerp(foot, fade))
		_vertex(Vector2(point.x, bottom), foot)
		if index > 0:
			_join()
	if relief <= 0.0:
		return
	var mineral: Color = _tone("8df4c5", "f8d080")
	var shadow: Color = _tone("021826", "132e31")
	for index in range(1, edge.size() - 1, 2):
		var point: Vector2 = edge[index]
		var slope: Vector2 = edge[index + 1] - edge[index - 1]
		var facing: bool = (MOON.x - point.x) * slope.y > 0.0
		var bright: bool = _random.randf() < (0.76 if facing else 0.24)
		var wash: Color = mineral if bright else shadow
		var width: float = _random.randf_range(2.0, 14.0) * relief
		var length: float = (bottom - point.y) * _random.randf_range(0.14, 0.92)
		var drift: float = sin(point.x * 0.076) * 0.12 + (0.08 if point.x < MOON.x else -0.08)
		var color: Color = Color(wash, relief * _random.randf_range(0.06, 0.34))
		for tier in 6:
			var depth: float = tier * 0.2
			var bend: float = length * depth * drift + sin(depth * 9.0 + point.x) * depth * 4.0
			var middle: Vector2 = point + Vector2(bend, length * depth)
			var side: float = width * (0.03 if tier == 0 else (1.0 - depth) * 0.8)
			_vertex(middle + Vector2(-side, 0), Color(color, color.a * (1.0 - depth)))
			_vertex(middle + Vector2(side, 0), Color(color, color.a * (1.0 - depth) * 0.45))
			if tier > 0:
				_join()
		var end: Vector2 = point + Vector2(drift * length * 0.6, length * 0.6)
		_mark(point, end, Color(wash, relief * 0.32), _random.randf_range(0.55, 2.1))
		if facing and index % 3 == 0:
			_mark(point, edge[index + 1], Color(IVORY, 0.61 * relief), 1.7)
		if index % 5 == 0 and absf(slope.y) < 5.0 and point.distance_to(Vector2(805,397)) > 34.0:
			_fir(point, _random.randf_range(4.0, 14.0) * relief, peak.darkened(0.24))


func _fir(root: Vector2, height: float, tint: Color) -> void:
	var twist: float = sin(root.x * 0.78) * height * 0.21
	var crown: Vector2 = root + Vector2(twist, -height)
	_mark(root + Vector2(0, 1), crown, tint, height * 0.086)
	for tier in 5:
		var level: float = tier * 0.134
		var side: float = -1.0 if tier % 2 == 0 else 1.0
		var tuft: Vector2 = crown.lerp(root, level) + Vector2(side * level * height * 0.44, 0)
		var span: float = height * (0.13 + level * 0.15 + 0.045 * sin(root.x + tier * 4.0))
		_mark(crown.lerp(root, level + 0.12), tuft, tint, height * 0.043)
		_oval(tuft, span, height * 0.062, tint, 7)
		if height > 11.0:
			for tip in 4:
				var offset: Vector2 = Vector2((tip - 1.5) * span * 0.63, height * sin(tip * 3.5 + tier + root.x) * 0.052)
				_oval(tuft + offset, span * 0.43, height * 0.055, tint, 7)
				_mark(tuft + offset, tuft + offset + Vector2(-0.07, -0.11) * height, tint, height * 0.068)


func _mountains() -> void:
	var fog: Color = _tone("b5d5bc", "ffe7ac")
	var far: Color = _tone("588f8b", "cf9363")
	var lake: Color = _tone("73b3a4", "e2ba7e")
	_ridge([110,258, 271,189, 332,246, 480,126, 522,168, 575,162, 630,191, 699,131,
			716,146, 735,188, 758,204, 812,155, 873,236, 911,224, 947,274, 965,262,
			985,284, 1005,265, 1019,263, 1059,207, 1087,224, 1146,115, 1191,189,
			1237,151, 1269,115, 1292,96, 1304,114, 1324,119, 1358,166, 1414,118,
			1446,107, 1473,61, 1484,74, 1493,118, 1525,130, 1546,160, 1625,130, 1830,250],
			370, far, fog, 4.8)
	_glow(Vector2(971, 269), 347, 88, Color(IVORY, 0.53))
	_ridge([268,281, 488,186, 591,237, 618,195, 634,176, 648,191, 677,234, 701,239,
			765,159, 789,210, 816,209, 877,268, 896,261, 915,280, 947,309, 968,302,
			980,318, 1009,330, 1038,308, 1053,270, 1065,278, 1117,219, 1161,254,
			1271,172, 1311,237, 1442,138, 1481,173, 1582,117, 1647,217, 1846,291],
			392, _tone("236878", "956e58"), fog, 4.0, 0.37)
	_glow(Vector2(979, 326), 278, 99, Color(fog, 0.84))
	_wisp([807,318, 920,334, 961,337, 1023,333, 1119,309], 25, Color(IVORY, 0.57))
	_ridge([575,281, 663,269, 685,251, 702,243, 719,213, 747,200, 757,177, 766,173,
			771,181, 783,166, 796,157, 803,127, 816,119, 824,133, 834,130, 841,156,
			847,195, 852,200, 858,151, 865,141, 872,165, 875,191, 885,211, 893,215,
			909,271, 923,287, 933,322, 974,357, 1005,382],
			407, _tone("105767", "70544b"), lake, 3.4, 0.91)
	_shape([811,128, 828,155, 831,189, 841,203, 837,214, 845,243, 859,275,
			831,251, 819,233, 822,217, 810,201, 815,177, 804,169], _tone("06283b", "503743", 0.7), Color(INK, 0.03))
	_stroke([865,142, 859,161, 858,183, 851,206, 857,216, 854,238, 870,275], Color(GOLD, 0.62), 1.8)
	_stroke([817,120, 825,137, 835,132, 842,161, 845,184, 851,201], Color(IVORY, 0.84), 1.35)
	_glow(Vector2(850, 185), 43, 104, Color(IVORY, 0.45))
	_wisp([615,200, 725,218, 820,221, 861,228, 942,230], 21, Color(fog, 0.61))
	_glow(Vector2(741, 245), 285, 74, Color(fog, 0.72))
	_ridge([220,349, 334,224, 439,169, 485,215, 530,182, 564,133, 579,116, 601,168,
			615,158, 624,177, 629,199, 650,212, 667,265, 700,266, 727,234, 743,247,
			772,284, 795,274, 810,255, 821,262, 833,288, 851,302, 866,333, 919,374, 956,395],
			435, _tone("062b3f", "443d41"), _tone("519992", "c79a66"), 4.1, 0.79)
	_ridge([978,399, 1012,373, 1031,350, 1037,320, 1054,306, 1067,261, 1087,249,
			1096,224, 1114,220, 1137,189, 1150,148, 1162,139, 1174,149, 1182,175,
			1191,171, 1207,186, 1228,247, 1266,211, 1279,184, 1309,139, 1338,154,
			1376,246, 1433,198, 1470,216, 1506,192, 1630,266, 1779,240, 1910,337],
			432, _tone("0e5160", "624748"), lake, 4.2, 0.89)
	_glow(Vector2(1165, 273), 202, 150, _tone("31c3ae", "ffbb66", 0.29))
	_glow(Vector2(1427, 233), 323, 124, Color(fog, 0.47))
	_wisp([1222,207, 1315,202, 1400,218, 1490,207, 1558,213, 1734,187], 39, Color(fog, 0.7))
	_wisp([1015,264, 1081,250, 1132,248, 1187,235, 1257,223, 1338,223], 36, Color(fog, 0.54))
	_ridge([1009,410, 1032,380, 1060,366, 1073,322, 1084,313, 1091,288, 1098,278,
			1113,276, 1124,281, 1130,271, 1140,273, 1149,254, 1163,247, 1169,218,
			1178,208, 1187,214, 1193,237, 1207,259, 1233,253, 1248,218, 1270,209,
			1281,174, 1292,155, 1310,195, 1321,193, 1354,288, 1419,258, 1463,298,
			1495,318, 1571,257, 1627,291, 1684,251, 1793,273, 1902,370],
			439, _tone("032c40", "322f3c"), _tone("316e72", "99734f"), 3.2, 1.0)
	_stroke([1160,251, 1147,266, 1149,292, 1133,314, 1130,333, 1117,357], _tone("74dec4", "ffd584", 0.52), 4.2)
	_stroke([1192,240, 1204,286, 1199,295, 1197,345, 1173,390], Color(INK, 0.55), 17)
	_stroke([1211,260, 1206,300, 1207,333, 1194,374], Color(INK, 0.5), 8)
	for index in 13:
		var point: Vector2 = Vector2(1133 + index * 2.7, 277 - index * 2.5 + sin(index * 2.0) * 3.0)
		_fir(point, _random.randf_range(6, 19), _tone("113c40", "443b35"))


func _falls() -> void:
	var spray: Color = _tone("beffe9", "fff2b4")
	_glow(Vector2(1105, 348), 50, 141, Color(spray, 0.28))
	_shape([1119,276, 1112,294, 1110,337, 1105,355, 1100,404, 1075,406,
			1095,364, 1100,335, 1103,298, 1108,277], Color(spray, 0.73), Color(spray, 0.13))
	_stroke([1136,273, 1120,275, 1109,280, 1105,294, 1103,336, 1097,364, 1082,402], Color(IVORY, 0.82), 2.2, 0.5)
	for index in 8:
		var shift: float = _random.randf_range(-4, 8)
		var end: float = _random.randf_range(363, 416)
		_stroke([1112+shift,278, 1107+shift,302, 1105+shift,336, 1100+shift,357,
				1099+shift-(end-357)*0.29,end], Color(spray, _random.randf_range(0.4, 0.87)), 1.7, 0.22)
	_stroke([1091,300, 1088,316, 1086,340, 1082,358, 1072,373], Color(spray, 0.73), 1.6)
	_stroke([903,280, 902,292, 905,324, 914,354], Color(spray, 0.68), 1.5)
	_glow(Vector2(1092, 393), 83, 77, Color(spray, 0.63))


func _sea_of_clouds() -> void:
	var gauze: Color = _tone("bfdfc9", "ffdc96")
	var light: Color = _tone("f1ecc9", "fff3bb")
	_glow(Vector2(919, 393), 510, 133, Color(gauze, 0.87))
	_glow(Vector2(975, 393), 220, 71, Color(light, 0.62))
	_glow(Vector2(723, 336), 272, 93, Color(gauze, 0.51))
	_glow(Vector2(1179, 379), 218, 64, Color(gauze, 0.46))
	_wisp([561,285, 683,302, 750,305, 821,324, 864,327, 917,339], 38, Color(gauze, 0.51))
	_wisp([664,305, 728,313, 770,323, 820,342, 930,352, 985,370], 47, Color(gauze, 0.76))
	_wisp([637,323, 712,327, 759,346, 812,357, 908,361], 20, Color(light, 0.66))
	_wisp([858,390, 932,383, 996,389, 1071,374, 1151,359, 1204,362, 1288,335], 44, Color(gauze, 0.7))
	_wisp([995,401, 1036,395, 1099,382, 1155,380, 1210,364, 1291,362], 21, Color(light, 0.49))
	_stroke([1146,364, 1184,361, 1178,351, 1168,354, 1180,359, 1228,354, 1279,344], Color(gauze, 0.77), 2.1)
	_stroke([849,359, 805,351, 789,340, 805,339, 804,345, 772,345, 742,337], Color(light, 0.64), 1.7)
	_wisp([1146,320, 1230,312, 1338,297, 1382,300, 1481,319, 1600,290, 1749,296], 62, Color(gauze, 0.64))
	_glow(Vector2(1407, 333), 376, 87, Color(gauze, 0.41))


func _river() -> void:
	var horizon: Color = _tone("93c5b2", "f8d286")
	var shallows: Color = _tone("388488", "a57a55")
	var deep: Color = _tone("124653", "344c49")
	_band(-2048, 422, 2048, 450, Color(horizon, 0.0), horizon)
	_band(-2048, 450, 2048, 520, horizon, shallows)
	_band(-2048, 520, 2048, 688, shallows, deep)
	_band(-2048, 688, 2048, 1020, deep, INK)
	_band(-2048, 1020, 2048, 1536, INK, INK)
	_glow(Vector2(990, 459), 275, 123, Color(IVORY, 0.54))
	_glow(Vector2(1020, 587), 359, 211, _tone("44c7aa", "ffaf3f", 0.23))
	_current = _curve([1002,440, 955,451, 943,460, 981,469, 1052,480, 1070,491,
			1044,502, 960,519, 928,538, 966,557, 1082,576, 1143,598, 1111,626,
			983,657, 930,700, 986,744, 1092,781, 1110,829, 1011,897, 988,1056], 12)
	var gold: Color = _tone("ffcd6b", "ffb941")
	for direction: float in [-1.0, 1.0]:
		for point in _current:
			var depth: float = point.y - 440.0
			var width: float = 13.0 + depth * 0.52
			var intensity: float = 1.0 - smoothstep(550.0, 963.0, point.y)
			_vertex(point, Color(gold, intensity * 0.76))
			_vertex(point + Vector2(width * direction, 0), Color(gold, 0.0))
			if point != _current[0]:
				_join()
	for index in 530:
		var sample: int = _random.randi_range(1, _current.size() - 2)
		var point: Vector2 = _current[sample].lerp(_current[sample + 1], _random.randf())
		var width: float = 5.0 + (point.y - 440.0) * 0.36
		var scatter: float = _random.randfn(0.0, 0.65)
		point.x += width * scatter
		var light: float = (1.0 - smoothstep(550.0, 909.0, point.y)) * _random.randf_range(0.36, 0.94)
		var tint: Color = IVORY if absf(scatter) < 0.42 else gold
		var length: float = _random.randf_range(0.13, 0.82) * width
		_mark(point - Vector2(length * 0.44, 0), point + Vector2(length, -0.8), Color(tint, light), _random.randf_range(0.7, 2.4))
	for index in 180:
		var point: Vector2 = Vector2(_random.randf_range(784, 1306), _random.randf_range(452, 765))
		_mark(point, point + Vector2(_random.randf_range(10, 79), -1.2), Color(horizon, 0.34), 1.25)
	_stroke([981,467, 1055,476, 1082,488, 1067,500, 1014,510], Color(IVORY, 0.77), 1.5)
	_stroke([956,522, 913,535, 945,554, 1066,574], Color(GOLD, 0.84), 2.7)
	_stroke([1094,572, 1145,588, 1163,606, 1101,632, 998,650], Color(GOLD, 0.68), 1.8)


func _house(center: float, ground: float, unit: float, tower: bool = false) -> void:
	var tile: Color = _tone("113137", "453030")
	var timber: Color = _tone("4c4033", "7b4625")
	var window: Color = Color("ffb236")
	var top: float = ground - unit * 11.0
	_glow(Vector2(center, top + 3), 44 * unit, 30 * unit, Color(window, 0.59))
	_band(center-14*unit, top, center+14*unit, ground, tile, timber)
	for pane in 5:
		var left: float = center + (pane * 5.1 - 12.4) * unit
		var tint: Color = window if pane % 2 == 0 else IVORY
		_band(left, top+3*unit, left+3.6*unit, ground-2*unit, tint, window)
		_mark(Vector2(left, top+6*unit), Vector2(left+5*unit, top+6*unit), timber, 0.95)
	for floor_index in (2 if tower else 1):
		var span: float = unit * (1.0 - floor_index * 0.27)
		var roof: float = top - 12.0 * unit * floor_index
		if floor_index > 0:
			_band(center-7*unit, roof, center+7*unit, top, tile, timber)
			_band(center-5*unit, roof+2*unit, center+5*unit, roof+6*unit, IVORY, window)
			_mark(Vector2(center, roof), Vector2(center, top), tile, 2.0)
		_shape([center-22*span,roof-4*span, center-15*span,roof-3*span, center-6*span,roof-8*span,
				center-4*span,roof-11*span, center+4*span,roof-11*span, center+8*span,roof-7*span,
				center+16*span,roof-3*span, center+22*span,roof-5*span, center+17*span,roof+unit,
				center,roof+2*unit, center-17*span,roof+unit], tile)
		_stroke([center-22*span,roof-4*span, center-13*span,roof-3*span, center-4*span,roof-11*span,
				center+4*span,roof-11*span, center+14*span,roof-4*span, center+22*span,roof-5*span], Color(GOLD, 0.89), 1.2)
		if tower and floor_index > 0:
			_mark(Vector2(center, roof-8*span), Vector2(center, roof-21*span), tile, 2.1)
			_oval(Vector2(center, roof-18*span), 1.4, 1.4, GOLD)
	_glow(Vector2(center, top+6*unit), 23*unit, 10*unit, Color(window, 0.55))


func _hamlet() -> void:
	var jade: Color = _tone("255957", "66503a")
	_ridge([864,429, 898,420, 917,401, 938,395, 956,409, 995,416, 1020,404,
			1047,410, 1069,389, 1086,394, 1106,406, 1134,425], 440, jade, _tone("548b7a", "b18250"), 1.9, 0.39)
	for index in 25:
		var point: Vector2 = Vector2(_random.randf_range(911, 1092), _random.randf_range(406, 427))
		_fir(point, _random.randf_range(7, 25), jade.darkened(0.24))
	_house(948, 431, 0.64)
	_house(978, 434, 0.86)
	_house(1012, 430, 1.11, true)
	_house(1047, 435, 0.81)
	_house(1072, 430, 0.55)
	_ridge([858,441, 906,428, 952,431, 965,435, 997,433, 1011,428, 1032,433,
			1060,434, 1092,424, 1148,437], 442, _tone("0c3436", "453635"), jade, 1.4)
	_stroke([908,441, 974,443, 1011,438, 1115,441], Color(IVORY, 0.89), 1.8)
	for index in 31:
		var point: Vector2 = Vector2(_random.randf_range(926, 1093), _random.randf_range(434, 441))
		_glow(point, 7, 5, Color("ffae3a", 0.7))
		_oval(point, 1.0, 0.8, IVORY, 6)


func _banks() -> void:
	var hill: Color = _tone("164551", "544236")
	var stone: Color = _tone("0b303a", "302e2b")
	var dusk: Color = _tone("206566", "946842")
	_ridge([1031,462, 1075,447, 1119,417, 1145,387, 1154,362, 1171,352, 1183,331,
			1201,326, 1216,310, 1223,278, 1238,261, 1256,246, 1280,248, 1306,275,
			1331,305, 1372,332, 1414,312, 1430,326, 1484,298, 1574,328, 1637,250, 1849,262],
			467, hill, dusk, 3.3, 0.84)
	_stroke([1043,464, 1124,468, 1261,469, 1383,466], Color(GOLD, 0.62), 1.15)
	_ridge([245,326, 362,310, 401,264, 449,279, 488,242, 504,212, 548,235, 558,269, 589,291,
			613,330, 697,375, 752,382, 818,420, 844,402, 866,408, 892,431, 919,442, 927,455],
			459, INK, _tone("2c7271", "8f6549"), 3.4, 0.69)
	_ridge([211,462, 350,392, 438,351, 512,409, 593,377, 659,399, 703,419,
			760,422, 837,447, 861,455, 883,470, 905,469, 936,485, 996,493],
			497, hill, _tone("275755", "594c3d"), 2.2, 0.62)
	_glow(Vector2(800, 395), 169, 93, _tone("a4dccc", "ffda80", 0.68))
	_glow(Vector2(866, 466), 219, 54, _tone("6fbbab", "ffc56f", 0.34))
	_stroke([798,495, 878,498, 928,495, 1002,496], Color(GOLD, 0.76), 1.9)
	_ridge([1033,540, 1069,531, 1113,511, 1139,478, 1156,470, 1193,453, 1209,433, 1236,421,
			1264,374, 1273,358, 1313,309, 1340,356, 1393,407, 1456,342, 1530,394, 1637,333, 1849,299],
			547, stone, _tone("194f53", "544633"), 3.0, 0.67)
	_stroke([1040,544, 1099,547, 1091,551, 1201,554], Color(GOLD, 0.71), 1.7)
	_ridge([1060,698, 1137,668, 1150,645, 1196,620, 1205,582, 1228,560, 1251,514,
			1276,496, 1311,440, 1338,454, 1370,472, 1443,395, 1486,429, 1503,414,
			1571,474, 1656,416, 1731,456, 1836,369], 705, INK, stone, 3.0, 0.51)
	_ridge([976,956, 1060,856, 1153,787, 1190,694, 1272,655, 1320,599, 1374,585, 1432,537,
			1487,575, 1576,510, 1697,546, 1811,497, 2048,469], 1160, INK, INK, 5.0, 0.26)
	for index in 30:
		var amount: float = _random.randf()
		var root: Vector2 = Vector2(1114, 514).lerp(Vector2(1287, 379), amount)
		root.y += sin(amount * 11.0) * 8.0
		_fir(root, _random.randf_range(9, 44), stone)
	_fir(Vector2(1222, 579), 61, INK)
	_fir(Vector2(1251, 566), 38, INK)
	_fir(Vector2(1278, 553), 78, INK)
	_shore([600,497, 704,501, 765,496, 854,498, 914,495, 955,498, 1007,495], hill, 18)
	_shore([858,456, 896,460, 919,458, 937,459], hill, 8)
	_shore([1021,466, 1056,467, 1098,469, 1125,465, 1142,462], hill, 9)
	_shore([1027,546, 1062,547, 1103,545, 1138,549, 1178,544, 1204,543], stone, 23)
	_shore([1051,704, 1085,707, 1145,702, 1171,704, 1203,696], INK, 37)
	_glow(Vector2(701, 492), 258, 69, _tone("70c5b2", "ebb86b", 0.41))
	_glow(Vector2(822, 400), 99, 51, _tone("d9e9ce", "ffdf89", 0.54))


func _shore(coords: Array, tint: Color, depth: float) -> void:
	var path: PackedVector2Array = _curve(coords)
	for index in path.size():
		var point: Vector2 = path[index]
		var strength: float = sin(PI * index / (path.size() - 1))
		_vertex(point - Vector2(0, 3), Color(tint, strength))
		_vertex(point + Vector2(0, depth), Color(tint, 0.0))
		if index > 0:
			_join()
	for index in path.size():
		var point: Vector2 = path[index]
		var scatter: Vector2 = Vector2(12 + 8 * cos(index * 3.2), -0.46)
		point.y += sin(index * 1.18) * 2.8
		_mark(point - scatter, point + scatter, Color(tint, 0.85), 1.9)
		if index % 3 == 0:
			_mark(point, point + scatter, Color(GOLD, 0.79), 1.3)


func _draw_glints() -> void:
	for index in 11:
		var progress: float = fposmod(_time * 0.44 + index * 0.271, 1.0)
		var level: float = 286.0 + progress * 106.0
		var across: float = 1107.0 + 5.0 * sin(index * 3.6) - progress * 5.0 - maxf(level - 336.0, 0.0) * 0.205
		var point: Vector2 = Vector2(across, level)
		_glints.draw_line(point, point + Vector2(-progress * 1.8, 8.0), Color(IVORY, sin(progress * PI) * 0.83), 1.1, true)
	for index in 26:
		var point: Vector2 = _current[9 + index * 6]
		var phase: float = _time * 1.8 + index * 7.47
		point.x += sin(index * 13.0) * (point.y - 428.0) * 0.32 + sin(phase) * 4.0
		var glint: float = pow(0.5 + 0.5 * cos(phase), 3.0)
		var length: Vector2 = Vector2(2.0 + glint * 8.0, 0.2)
		_glints.draw_line(point - length, point + length, Color(IVORY, glint), 1.35, true)
	for index in 12:
		var progress: float = fposmod(_time * 0.087 + index * 0.618, 1.0)
		var point: Vector2 = Vector2(870 + 91 * sin(index * 9.0) - 46 * progress, 586 - 175 * progress)
		point.x += sin(_time + 4.0 * index) * 5.0
		var alpha: float = sin(PI * progress) * (0.63 + 0.32 * cos(_time * 2.7 + index))
		_glints.draw_texture_rect(_bloom, Rect2(point - Vector2(8, 8), Vector2(16, 16)), false, Color(GOLD, alpha * 0.49))
		_glints.draw_circle(point, 1.3, Color(IVORY, alpha), true, -1, true)


func _pine() -> void:
	var bark: Color = Color("07191d")
	var shade: Color = Color("03202a")
	var rim: Color = _tone("7d916a", "d39246")
	_stroke([645,611, 617,574, 612,534, 584,503, 580,474, 595,450, 637,427,
			648,407, 644,380, 673,352, 677,329, 710,316], bark, 33, 2.8)
	_stroke([630,615, 607,565, 603,537, 579,507, 571,475, 594,445, 622,436], shade, 16)
	_stroke([619,548, 625,528, 602,505, 594,475, 614,449, 642,428], bark, 12)
	_stroke([611,440, 570,430, 549,403, 553,375, 539,355, 486,341], bark, 15, 2)
	_stroke([555,409, 581,395, 595,373, 591,341, 611,322], bark, 8)
	_stroke([647,410, 669,395, 679,376, 719,373, 744,349, 764,339], bark, 9, 1.3)
	_stroke([721,374, 704,355, 703,340], bark, 4.5)
	_stroke([648,381, 630,363, 623,328, 643,309], bark, 7)
	_stroke([670,361, 685,344, 682,312, 691,300, 730,292], bark, 7)
	_stroke([683,320, 668,297, 671,273], bark, 4)
	_stroke([579,482, 553,478, 518,450, 488,454, 461,433], bark, 8, 1)
	_stroke([634,435, 654,432, 666,416, 682,413], bark, 5)
	_stroke([644,438, 652,453, 649,460, 662,469], bark, 3.8)
	_stroke([624,551, 625,527, 602,505, 596,483, 602,467, 628,443, 642,428], rim, 2.1, 0.42)
	_stroke([650,407, 650,380, 665,367, 675,351, 679,329], rim, 1.7)
	_stroke([656,403, 672,394, 685,377, 715,374, 738,358], rim, 1.5)
	_stroke([645,423, 658,412, 660,396], Color(GOLD, 0.62), 1.3)
	for index in 9:
		var offset: float = _random.randf_range(-8.0, 8.0)
		var light: Color = Color(rim, _random.randf_range(0.08, 0.37))
		_stroke([635+offset,610, 614+offset,565, 610+offset,536, 590+offset,506,
				582+offset,477, 595+offset,453, 634+offset,430, 646+offset,410], light, 1.8, 0.35)
	_oval(Vector2(606,530), 6, 9, bark)
	_stroke([609,541, 601,533, 606,525, 611,534, 606,532], Color(rim, 0.68), 1.9)
	_bough(Vector2(510,348), 65, 26)
	_bough(Vector2(575,347), 41, 19)
	_bough(Vector2(590,375), 61, 19)
	_bough(Vector2(475,425), 76, 24)
	_bough(Vector2(534,437), 37, 12)
	_bough(Vector2(601,318), 41, 15)
	_bough(Vector2(641,307), 50, 18)
	_bough(Vector2(667,284), 42, 17)
	_bough(Vector2(700,287), 49, 14)
	_bough(Vector2(746,304), 43, 15)
	_bough(Vector2(705,317), 37, 12)
	_bough(Vector2(710,345), 32, 11)
	_bough(Vector2(755,339), 45, 14)
	_bough(Vector2(686,404), 29, 10)


func _bough(center: Vector2, wide: float, tall: float) -> void:
	var ink: Color = _tone("041b21", "112529")
	var jade: Color = _tone("1d6257", "747037")
	var edge: Color = _tone("74ba84", "eaae48")
	for index in 30:
		var along: float = _random.randf_range(-1, 1)
		var crown: float = 1.0 - along * along
		var level: float = _random.randf_range(-0.9, 0.64) * crown + sin(along * 8.0) * 0.21
		var point: Vector2 = center + Vector2(along * wide, level * tall - along * 2.6)
		var tint: Color = ink.lerp(jade, _random.randf_range(0.04, 0.65) * maxf(0.0, -level))
		var spread: float = _random.randf_range(0.14, 0.32)
		_oval(point, wide * spread, tall * _random.randf_range(0.27, 0.71), tint, 8)
		for needle in 10:
			var angle: float = _random.randf_range(-3.4, 0.32)
			var end: Vector2 = point + Vector2(cos(angle) * 1.4, sin(angle)) * _random.randf_range(0.27, 1.06) * tall
			var bright: bool = end.y < center.y - 0.6 * tall and needle % 3 == 0
			_mark(point, end, jade if bright else tint, _random.randf_range(1.0, 2.7))
			if bright:
				_mark(end, end + Vector2(2.4, -1.3), Color(edge, 0.64), 1.53)
				_oval(end + Vector2(-3, 2.0), 2, 0.7, Color(edge, 0.41), 5)


func _ledge() -> void:
	var dark: Color = Color("051722")
	var flank: Color = _tone("0d3340", "182b32")
	var face: Color = _tone("1f504f", "594332")
	var rim: Color = _tone("d2c67e", "ffd16a")
	_shape([-2048,463, 340,464, 400,487, 477,507, 519,543, 572,558, 592,591,
			662,604, 748,592, 789,585, 848,580, 879,585, 898,594, 877,610,
			856,616, 834,637, 826,636, 804,670, 794,675, 779,719, 745,749, 716,811,
			641,876, 587,992, 476,1068, 320,1360, -2048,1360], flank, dark)
	_shape([455,554, 576,593, 724,609, 793,597, 863,598, 821,625, 762,639, 734,675,
			695,678, 635,755, 614,811, 398,859], Color("031723"))
	_shape([887,591, 876,610, 845,618, 834,636, 830,620, 786,623, 811,609, 855,599], face, dark)
	_shape([832,621, 822,634, 818,631, 806,665, 787,680, 797,648, 781,652, 794,629], face, dark)
	_shape([749,639, 784,630, 745,676, 735,715, 707,725, 723,679], flank, dark)
	_stroke([887,595, 866,605, 849,604, 827,613, 788,617], Color(rim, 0.61), 2.2)
	_stroke([865,613, 843,618, 822,640, 809,651, 793,686], Color(rim, 0.45), 1.4)
	_stroke([790,640, 769,653, 746,694, 710,729], face, 3)
	for index in 100:
		var point: Vector2 = Vector2(_random.randf_range(545, 834), _random.randf_range(616, 738))
		if point.x + (point.y - 615.0) * 0.7 < 826.0:
			_mark(point, point + Vector2(-_random.randf_range(2, 24), _random.randf_range(6, 49)), Color(face, _random.randf_range(0.11, 0.48)), _random.randf_range(1, 7))
	_shape([492,540, 553,558, 605,571, 673,593, 713,590, 740,585, 775,581,
			794,582, 812,577, 843,578, 869,582, 897,591, 861,598, 792,596, 718,611,
			661,608, 597,592, 553,586], _tone("234443", "483d33"), _tone("426257", "92613c"))
	_stroke([665,598, 724,593, 777,584, 807,585, 842,580, 876,586, 896,592], rim, 1, 2.5)
	_stroke([894,593, 849,593, 785,596, 767,599, 706,604], Color(rim, 0.82), 2.0)
	_glow(Vector2(839, 583), 97, 25, Color("ffb12d", 0.44))
	_oval(Vector2(794, 588), 46, 4.2, Color(dark, 0.86))
	_stroke([614,565, 628,591, 656,600, 702,597, 720,600], dark, 29)
	_stroke([619,571, 599,580, 564,574, 532,587], dark, 21)
	_stroke([622,576, 642,591, 671,593, 704,588], Color(rim, 0.55), 2.6)
	_stroke([642,596, 678,603, 708,602, 717,612], dark, 9)
	for index in 220:
		var across: float = _random.randf_range(495, 886)
		var level: float = 585.0 + 10.0 * sin((across - 565.0) * 0.018)
		var point: Vector2 = Vector2(across, level + _random.randf_range(3, 19))
		var tint: Color = rim if index % 6 == 0 else face
		_mark(point, point + Vector2(_random.randf_range(-12, -1), 1.8), Color(tint, 0.8), _random.randf_range(0.6, 2.4))
	for index in 140:
		var across: float = _random.randf_range(496, 752)
		var root: Vector2 = Vector2(across, 589 - maxf(0, 612-across) * 0.34 + _random.randf_range(0, 14))
		_grass(root, _random.randf_range(5, 33), index % 6 == 0)
	for index in 22:
		var root: Vector2 = Vector2(_random.randf_range(845, 872), _random.randf_range(584, 588))
		_grass(root, _random.randf_range(4, 16), index % 3 == 0)


func _grass(root: Vector2, height: float, bright: bool) -> void:
	var tint: Color = _tone("acc581", "ffd26c") if bright else Color("0b2828")
	var sway: float = _random.randf_range(-1.1, 0.46) * height
	_stroke([root.x,root.y, root.x+sway*0.3,root.y-height*0.7, root.x+sway,root.y-height], tint, 1.7)


func _draw_silk() -> void:
	_ribbon(Vector2(791,383), 73, 8, 4.0, 6.0, 4.1, Color("842033"), Color("f24a2a"))
	_ribbon(Vector2(790,421), 105, 35, 2.1, 11.0, 6.3, Color("7c1430"), Color("ef4030"))
	_ribbon(Vector2(793,419), 132, -1, 0.4, 10.0, 13.5, Color("b11e32"), Color("ff5833"))
	_ribbon(Vector2(786,490), 91, 58, 1.9, 10.0, 15.0, Color("46757b"), Color("e3efd8"))
	_ribbon(Vector2(789,479), 117, 21, 3.7, 11.0, 8.2, Color("a11a31"), Color("f64723"))


func _ribbon(start: Vector2, length: float, drop: float, phase: float, lift: float, width: float, dark: Color, lit: Color) -> void:
	const COUNT: int = 20
	var cloth: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	cloth.resize(COUNT * 2)
	colors.resize(COUNT * 2)
	for index in COUNT:
		var amount: float = float(index) / (COUNT - 1)
		var wave: float = 7.6 * amount + phase - 2.3 * _time
		var fold: float = sin(wave) * 0.64 + sin(amount * 7.3 + phase) * 0.76
		var point: Vector2 = start + Vector2(-amount * length, drop * amount + lift * fold * sqrt(amount))
		var half: Vector2 = Vector2(0, (0.42 + 0.11 * cos(wave)) * width * (1.0 - 0.93 * amount * amount))
		var tint: Color = dark.lerp(lit, 0.52 + 0.46 * cos(wave))
		cloth[index] = point - half
		cloth[COUNT * 2 - 1 - index] = point + half
		colors[index] = tint.lerp(lit, 0.42)
		colors[COUNT * 2 - 1 - index] = tint.darkened(0.19)
	_silk.draw_polygon(cloth, colors)
	_silk.draw_polyline(cloth.slice(0, COUNT), Color(IVORY, 0.51), 0.86, true)


func _boy() -> void:
	var blue: Color = Color("204453")
	var wrap: Color = Color("62817d")
	var leather: Color = Color("132631")
	_oval(Vector2(776,590), 16, 2.3, INK)
	_oval(Vector2(823,585), 18, 2.1, INK)
	_shape([778,501, 803,495, 795,530, 789,549, 785,553, 780,578, 767,578,
			770,554, 767,544, 772,535], blue, leather)
	_shape([795,495, 819,494, 827,524, 825,544, 821,550, 824,576, 811,577,
			806,555, 802,548, 805,534], blue, INK)
	_shape([771,550, 789,545, 782,554, 779,570, 769,572], wrap, blue)
	_shape([806,546, 822,543, 820,550, 823,569, 811,571], wrap, blue)
	for index in 4:
		var level: float = 554.0 + 4.6 * index
		_mark(Vector2(783-index, level), Vector2(769, level+4), Color("bed0ad"), 1.5)
		_mark(Vector2(822, level-3), Vector2(808+index, level), Color("e7cd86"), 1.6)
	_shape([767,568, 779,570, 779,580, 784,584, 791,585, 792,590, 761,591,
			761,584, 764,580], leather, Color("07141d"))
	_shape([810,568, 824,566, 825,575, 832,579, 839,580, 842,584, 840,586,
			811,586, 809,581], leather, Color("091820"))
	_stroke([791,587, 779,585, 777,573, 768,571], Color("ba9557"), 1.55)
	_stroke([841,583, 829,580, 823,575, 822,568, 811,570], GOLD, 1.9, 0.47)
	_stroke([841,585, 824,586, 812,585], Color("ac8051"), 1.4, 0.52)
	_robe()
	_sleeves()
	_head()


func _robe() -> void:
	var outline: Color = Color("163841")
	var cold: Color = Color("497784")
	var jade: Color = Color("90b9b6")
	var silk: Color = _tone("e5f4e5", "ffefd0")
	var light: Color = Color("fffae3")
	_shape([780,466, 814,465, 819,491, 833,525, 837,539, 820,545, 810,542, 799,552,
			776,549, 758,560, 733,561, 716,555, 741,538, 718,533, 744,513, 766,495],
			Color("092435"), Color("396572"))
	_shape([776,477, 815,476, 821,497, 828,519, 834,536, 816,540, 805,533, 790,541,
			770,541, 750,552, 724,550, 706,539, 724,539, 738,531, 757,512],
			jade, silk)
	_shape([789,480, 812,481, 822,507, 832,535, 817,538, 807,531, 801,513], light, IVORY)
	_shape([805,492, 811,514, 820,536, 805,527, 799,511, 791,503, 774,531, 751,544, 788,497], cold, jade)
	_shape([775,493, 797,481, 781,511, 759,537, 741,545, 721,544, 740,534, 757,515], cold, Color("c3e0d8"))
	_shape([790,498, 780,522, 793,517, 799,538, 787,535, 765,541, 746,550, 768,533],
			light, Color("acd0c8"))
	_stroke([818,488, 829,520, 834,536, 819,540, 807,534], GOLD, 2.2, 0.65)
	_stroke([718,545, 743,550, 770,540, 788,540, 805,535], Color("ffeabd"), 2.8)
	_stroke([781,514, 752,541, 729,543], Color("edf9de"), 2.5)
	_stroke([812,486, 812,500, 821,523], Color("f5cc85"), 1.5)
	_shape([786,418, 807,414, 821,423, 826,444, 817,467, 816,480, 780,482,
			772,458, 773,432], outline)
	_shape([785,421, 806,416, 818,423, 820,452, 813,475, 783,478, 777,458, 773,433], silk, jade)
	_shape([777,434, 795,443, 813,448, 797,448, 785,444, 799,457, 812,461, 805,469,
			782,474, 780,459], Color("8eb9b7"), cold)
	_shape([780,431, 801,436, 813,429, 805,447, 809,457, 797,444], Color("fff7d7"), Color("c1e1d4"))
	_stroke([791,433, 803,440, 816,427], Color("cca862"), 1.25)
	_stroke([793,452, 795,459, 800,464, 805,458, 806,453], Color("c7ac68"), 1.26, 0.67)
	_shape([800,446, 803,453, 800,461, 797,454], Color("fff5ba"), Color("ceb272"))
	_mark(Vector2(800,464), Vector2(800,469), GOLD, 1.6)
	_stroke([782,465, 792,472, 812,474], Color(silk, 0.84), 2.3)
	_shape([779,473, 794,476, 816,472, 817,483, 793,487, 778,484], Color("682633"), Color("ab2524"))
	_stroke([779,474, 792,477, 813,474], Color("ff6630"), 3.6, 1.1)
	_stroke([782,484, 794,486, 815,482], GOLD, 1.3, 0.65)
	_shape([782,478, 785,485, 773,497, 752,498, 737,508, 742,498, 769,491], Color("c52d2c"), Color("f54a25"))
	_oval(Vector2(797,481), 5.4, 5.1, Color("ac682b"))
	_oval(Vector2(797,481), 3.8, 3.6, GOLD)
	_oval(Vector2(797,481), 2.4, 2.4, Color("367a70"))
	_stroke([797,484, 798,492, 791,503], Color("ab562d"), 1.35, 0.6)
	_oval(Vector2(793,500), 2, 2.7, GOLD)
	_stroke([793,502, 789,508, 784,512], Color("b42825"), 3.6)


func _sleeves() -> void:
	var ink: Color = Color("224450")
	var blue: Color = Color("517989")
	var sea: Color = Color("aacec6")
	var white: Color = Color("f9f8df")
	var skin: Color = Color("f5b16c")
	_shape([758,489, 766,493, 764,502, 760,508, 756,508, 753,505, 755,498], Color("bb7250"), skin)
	_stroke([758,506, 759,501, 762,499], Color("874138"), 0.92)
	_shape([784,423, 775,427, 769,441, 767,454, 758,471, 740,482, 745,493, 765,500,
			774,483, 784,457, 790,444], ink)
	_shape([784,423, 776,428, 771,443, 768,460, 760,471, 744,483, 746,491,
			759,495, 773,479, 783,450, 790,442], Color("dbede0"), blue)
	_shape([784,430, 777,457, 767,472, 750,483, 769,463, 773,441], white, sea)
	_shape([775,465, 773,474, 762,494, 754,492, 765,487, 755,485], sea, Color("e1ece0"))
	_stroke([784,424, 776,428, 770,443, 769,452], Color("fff9da"), 2.5)
	_stroke([743,486, 750,492, 762,496], Color("ecc478"), 1.9)
	_shape([814,425, 821,423, 828,435, 835,455, 845,463, 856,465, 857,479,
			842,489, 820,497, 815,482, 813,461, 809,448], ink)
	_shape([813,425, 819,423, 826,436, 833,455, 843,463, 853,465, 851,477,
			837,490, 821,495, 816,481, 813,461, 809,445], white, sea)
	_shape([815,437, 817,459, 828,472, 841,470, 828,478, 825,490, 818,481, 817,462, 811,448],
			blue, Color("7aa8ac"))
	_shape([821,426, 833,456, 851,466, 840,467, 828,460, 826,456], Color("fffcee"), Color("ffda88"))
	_shape([847,465, 857,465, 859,477, 848,483, 838,489, 844,477], Color("664334"), Color("17343c"))
	_stroke([846,465, 846,476, 840,485, 829,490], GOLD, 2.0, 1.15)
	_stroke([819,424, 827,440, 835,455, 848,464, 855,464], Color("fff4bb"), 2.5, 1.0)
	_shape([855,466, 862,467, 866,469, 871,469, 874,472, 873,476, 871,478, 866,478, 863,475,
			859,475, 856,476], Color("fff1b1"), skin)
	_stroke([862,469, 866,470, 869,473, 871,472], Color("ffe6a0"), 2.3)
	_stroke([873,474, 869,475, 866,472, 864,472], Color("a74927"), 1.5)
	_mark(Vector2(870,478), Vector2(869,475), Color("ae5430"), 1.2)
	_mark(Vector2(867,477), Vector2(867,474), Color("ae5430"), 1.2)


func _head() -> void:
	var hair: Color = Color("081825")
	var sheen: Color = Color("26505a")
	var vermilion: Color = Color("f24526")
	var ruby: Color = Color("8e1927")
	var skin: Color = Color("ffce89")
	_shape([796,398, 811,384, 818,389, 819,396, 823,400, 820,401, 820,405,
			818,410, 811,411, 811,421, 803,424, 793,417], skin, Color("b95b3b"))
	_stroke([818,390, 819,395, 823,400, 820,402, 818,409, 812,411], Color("ffe6a0"), 1.8, 0.9)
	_mark(Vector2(819,396), Vector2(815,395), hair, 1.5)
	_shape([790,383, 784,375, 785,369, 791,365, 800,367, 804,372, 803,378, 798,383], hair)
	_stroke([787,374, 791,369, 799,369, 801,375, 796,379], sheen, 2.3)
	_stroke([792,365, 801,367, 804,373, 802,380], GOLD, 1.3)
	_stroke([786,377, 794,381, 804,378], vermilion, 5.0, 2.2)
	_mark(Vector2(805,375), Vector2(776,384), Color("ecc675"), 2.1)
	_oval(Vector2(782,382), 2.4, 2.2, GOLD)
	_shape([788,409, 784,400, 785,390, 791,383, 799,379, 807,379, 816,382,
			821,389, 822,394, 816,390, 817,398, 813,403, 810,398, 806,398, 808,406,
			804,413, 794,417, 785,413, 790,413], hair, Color("112630"))
	_shape([789,400, 785,398, 780,404, 772,404, 779,401, 785,390, 790,389], hair)
	_stroke([793,390, 786,402, 781,411, 765,413, 751,407], hair, 4.1)
	_stroke([793,405, 789,412, 778,416, 767,415], hair, 3)
	_stroke([793,386, 782,391, 772,388, 760,389], hair, 2.1)
	_stroke([790,400, 791,390, 799,383, 808,383], sheen, 2.7)
	_stroke([795,403, 796,390, 802,385], Color("386264"), 1.35)
	_stroke([806,382, 802,387, 800,400, 792,410], sheen, 1.9)
	_stroke([799,379, 809,379, 818,384, 821,391], Color("ffe5a5"), 1.55)
	_stroke([810,385, 815,392, 815,405, 811,410], hair, 2.8)
	_stroke([810,400, 807,398, 807,403, 810,405], skin, 1.55)
	_shape([789,410, 798,414, 811,411, 817,417, 814,426, 802,432, 784,426, 779,418],
			vermilion, ruby)
	_stroke([781,416, 797,421, 815,416], Color("ff6a36"), 3.2)
	_stroke([785,422, 802,427, 816,420], Color("c71a22"), 4.1, 1.2)
	_stroke([814,414, 817,418, 815,423, 804,430], GOLD, 1.45, 0.5)


func _lamp() -> void:
	var ember: Color = Color("ff8d19")
	var copper: Color = Color("a43a17")
	var lacquer: Color = Color("63201d")
	var center: Vector2 = Vector2(867, 508)
	_glow(center, 108, 108, Color(ember, 0.28))
	_glow(center, 71, 84, Color("ff7110", 0.53))
	_glow(center, 49, 58, Color("ffb528", 0.8))
	_stroke([867,475, 861,482, 857,491], lacquer, 1.7, 1.2)
	_stroke([868,475, 873,483, 877,491], Color("79341c"), 1.65, 1.3)
	_stroke([869,476, 874,483, 877,491], GOLD, 0.94, 0.59)
	_stroke([867,524, 867,536, 864,547, 858,553], Color("b72d1f"), 4.1, 0.6)
	_stroke([868,535, 866,549, 861,557], Color("f65e16"), 2.1)
	_oval(Vector2(867,533), 2.7, 3.7, lacquer)
	_oval(Vector2(867,533), 2.0, 2.7, GOLD)
	_shape([856,492, 877,492, 883,500, 882,514, 876,523, 858,523, 852,514, 851,501], copper, lacquer)
	_shape([857,493, 876,493, 881,501, 880,514, 875,521, 859,521, 854,514, 853,501],
			Color("ffae22"), Color("ff6813"))
	_shape([862,494, 872,494, 876,503, 875,514, 872,521, 862,521, 858,513, 858,502],
			Color("fff58e"), Color("ffd133"))
	_stroke([858,492, 854,502, 855,513, 860,522], GOLD, 1.35, 0.87)
	_stroke([876,493, 880,502, 879,514, 875,521], GOLD, 1.3, 0.61)
	_stroke([862,492, 858,503, 859,513, 863,522], copper, 1.24, 0.9)
	_stroke([872,492, 876,503, 875,513, 872,522], copper, 1.24, 0.9)
	_shape([850,495, 857,490, 863,489, 867,485, 871,489, 877,490, 884,495, 867,496], copper, lacquer)
	_stroke([851,494, 858,490, 867,489, 875,490, 883,494], GOLD, 1.5, 0.95)
	_oval(Vector2(867,487), 2.5, 2.9, GOLD)
	_shape([855,520, 861,522, 867,519, 873,522, 879,520, 876,526, 869,527,
			867,530, 864,527, 858,526], copper, lacquer)
	_stroke([855,520, 861,522, 867,519, 873,522, 879,520], GOLD, 1.4, 1.1)
	_mark(Vector2(858,525), Vector2(876,525), Color("ffb02a"), 1.8)
	_lantern = _bake(HAND)
	_glow(center, 27, 34, Color("fff85e", 0.92))
	_glow(center, 15, 22, Color("ffffcf", 0.98))
	_shape([867,516, 863,511, 864,506, 868,498, 868,504, 871,509, 870,514], Color("fffdd5"))
	_flame = _bake(HAND, _lantern)


func _shade() -> void:
	var sea: Color = Color("041923")
	var deep: Color = Color("02141e")
	var stops: PackedVector2Array = _points([-2048,1, 0,1, 275,0.99, 440,0.97, 515,0.94,
			553,0.90, 594,0.73, 642,0.44, 705,0.13, 781,0, 1165,0, 1300,0.18, 1580,0.59, 2048,1])
	for index in stops.size():
		var stop: Vector2 = stops[index]
		_vertex(Vector2(stop.x, -512), Color(sea, stop.y))
		_vertex(Vector2(stop.x, 1536), Color(deep, stop.y))
		if index > 0:
			_join()
	_glow(Vector2(342, 314), 624, 619, Color("0d4247", 0.49))
	_glow(Vector2(151, 378), 424, 451, Color("062631", 0.43))
	_band(-2048, -349, 2048, 99, Color(deep, 0.73), Color(deep, 0.0))
	_band(-2048, 598, 2048, 910, Color(deep, 0.0), Color(deep, 0.86))
	_band(-2048, 910, 2048, 1536, Color(deep, 0.86), Color(deep, 1.0))
