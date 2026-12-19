extends RefCounted

const SKY: Texture2D = preload("res://assets/map/huashan-hd/mountain-sky.png")
const FAR: Texture2D = preload("res://assets/map/huashan-hd/mountain-far-bg.png")
const RIDGE: Texture2D = preload("res://assets/map/huashan-hd/mountain-mid-bg.png")
const MIST: Texture2D = preload("res://assets/map/foothill-courtyard/silver-mist.png")
const ROCK: Texture2D = preload("res://assets/map/huashan/rock-material.png")
const CENTER: Vector2 = Vector2(640, 552)
const RADII: Vector2 = Vector2(640, 53)
const STEP: float = TAU / 192.0
const FORMATION = [
	Vector4(128, 248, 0.92, 0.24), Vector4(183, 217, 0.36, -0.42),
	Vector4(222, 256, 0.22, 0.56), Vector4(576, 273, 0.39, 0.35),
	Vector4(754, 207, 0.64, -0.32), Vector4(793, 185, 0.24, 0.48),
	Vector4(1115, 196, 0.33, -0.54), Vector4(1181, 236, 1.02, -0.17)
]

var _sky: ArrayMesh
var _distance: ArrayMesh
var _afterglow: ArrayMesh
var _lightning: ArrayMesh
var _valley: ArrayMesh
var _tablet: ArrayMesh
var _fragment: ArrayMesh
var _foundation: ArrayMesh
var _jade: ArrayMesh
var _bronze: ArrayMesh


class Layer:
	var vertices: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	func quad(first: Vector2, second: Vector2, third: Vector2, fourth: Vector2,
			start: Color, finish: Color) -> void:
		var base: int = vertices.size()
		vertices.append(first)
		vertices.append(second)
		vertices.append(third)
		vertices.append(fourth)
		colors.append(start)
		colors.append(start)
		colors.append(finish)
		colors.append(finish)
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 3)

	func wash(top: float, bottom: float, high: Color, low: Color) -> void:
		quad(Vector2(0, top), Vector2(1280, top), Vector2(1280, bottom), Vector2(0, bottom), high, low)

	func stroke(start: Vector2, finish: Vector2, width: float, ink: Color, taper: float = 1.0) -> void:
		var normal: Vector2 = (finish - start).orthogonal().normalized()
		var core: Vector2 = normal * maxf(0.0, width - 1.0) * 0.5
		var edge: Vector2 = normal * (width + 1.0) * 0.5
		var fade: Color = Color(ink, 0.0)
		if width > 1.0:
			quad(start - core, start + core, finish + core * taper, finish - core * taper, ink, ink)
		quad(start + core, finish + core * taper, finish + edge * taper, start + edge, ink, fade)
		quad(start - core, finish - core * taper, finish - edge * taper, start - edge, ink, fade)

	func trace(path: PackedVector2Array, width: float, ink: Color) -> void:
		for index in range(1, path.size()):
			stroke(path[index - 1], path[index], width, ink)

	func glow(origin: Vector2, extent: Vector2, ink: Color) -> void:
		var previous: Vector2 = origin + Vector2(extent.x, 0)
		for index in range(1, 33):
			var point: Vector2 = origin + Vector2.from_angle(TAU * index / 32.0) * extent
			quad(origin, origin, previous, point, ink, Color(ink, 0.0))
			previous = point

	func bake(origin: Vector2 = Vector2.ZERO, span: Vector2 = Vector2.ZERO) -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		if span != Vector2.ZERO:
			var uv: PackedVector2Array = PackedVector2Array()
			for point: Vector2 in vertices:
				uv.append((point - origin) / span)
			arrays[Mesh.ARRAY_TEX_UV] = uv
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.set_meta("raw",arrays)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


func _init() -> void:
	_build_sky()
	_tablet = _build_tablet()
	_fragment = _build_fragment()
	_build_terrace()


func paint(c: CanvasItem, t: float, phase: int, flash: float) -> void:
	var dusk: bool = phase == 2
	var light: float = clampf(flash, 0.0, 1.0)
	var drift: float = sin(t * 0.103) * 32.0
	sink.draw_mesh(_sky, SKY)
	sink.draw_mesh(_distance, null)
	if dusk:
		sink.draw_mesh(_afterglow, null)
	if light > 0.0:
		var gleam: Color = Color("ffe2d6") if dusk else Color("d0f4ff")
		sink.draw_mesh(_lightning, null, Transform2D.IDENTITY, Color(gleam, light))
	sink.draw_texture_rect(FAR, Rect2(0, 78, 1280, 564), false, Color(0.72, 0.86, 0.74, 0.86))
	var haze: Color = Color(1.0, 0.62, 0.51, 0.68) if dusk else Color(0.92, 1.0, 0.96, 0.64)
	sink.draw_texture_rect(MIST, Rect2(82 + drift, 270, 976, 163), false, haze)
	sink.draw_texture_rect(MIST, Rect2(625 - drift, 251, 620, 194), false, Color(haze, 0.44))
	_float_stones(c, t, dusk)
	sink.draw_texture_rect(RIDGE, Rect2(0, 0, 1280, 610), false, Color(0.49, 0.66, 0.56, 0.96))
	sink.draw_mesh(_valley, null)
	var breeze: float = sin(t * 0.16 + 1.3) * 47.0
	sink.draw_texture_rect(MIST, Rect2(48 - breeze, 384, 765, 145), false, Color(0.88, 1.0, 0.95, 0.68))
	sink.draw_texture_rect(MIST, Rect2(398 + breeze, 402, 834, 140), false, haze)
	_motes(c, t, dusk)
	sink.draw_mesh(_foundation, ROCK)
	sink.draw_mesh(_jade, null)
	var metal: Color = Color("ffaf8c") if dusk else Color.WHITE
	sink.draw_mesh(_bronze, null, Transform2D.IDENTITY, metal)


func _build_sky() -> void:
	var sky: Layer = Layer.new()
	sky.wash(0, 556, Color("cfdbcf"), Color("cfdbcf"))
	_sky = sky.bake(Vector2(1520, 0), Vector2(-1536, 1024))
	var air: Layer = Layer.new()
	air.wash(0, 190, Color("060f20ee"), Color("1127373c"))
	air.wash(190, 435, Color("1127373c"), Color("559baada"))
	air.glow(Vector2(444, 306), Vector2(426, 243), Color("add9d74a"))
	_distance = air.bake()
	var sunset: Layer = Layer.new()
	sunset.wash(118, 276, Color("90303900"), Color("b03a3080"))
	sunset.wash(276, 427, Color("b03a3080"), Color("70233900"))
	sunset.glow(Vector2(829, 256), Vector2(445, 138), Color("f063393a"))
	_afterglow = sunset.bake()
	var storm: Layer = Layer.new()
	storm.glow(Vector2(708, 181), Vector2(268, 63), Color("ffffff2a"))
	storm.glow(Vector2(643, 193), Vector2(119, 42), Color("ffffff23"))
	var path: PackedVector2Array = PackedVector2Array([
		Vector2(532, 220), Vector2(583, 204), Vector2(601, 206), Vector2(639, 183),
		Vector2(636, 191), Vector2(665, 178), Vector2(688, 181), Vector2(734, 150),
		Vector2(761, 154), Vector2(814, 133)
	])
	storm.trace(path, 4.0, Color("ffffff0d"))
	storm.trace(path, 1.25, Color("ffffff47"))
	storm.trace(PackedVector2Array([path[6], Vector2(704, 181), Vector2(722, 173),
			Vector2(742, 175)]), 1.0, Color("ffffff35"))
	_lightning = storm.bake()
	var valley: Layer = Layer.new()
	valley.wash(189, 408, Color("16334300"), Color("2f556c70"))
	valley.wash(408, 556, Color("2f556c70"), Color("0c1c31a0"))
	valley.glow(Vector2(935, 363), Vector2(342, 189), Color("81abb12e"))
	_valley = valley.bake()


func _build_tablet() -> ArrayMesh:
	var block: Layer = Layer.new()
	block.quad(Vector2(-21, -34), Vector2(7, -42), Vector2(19, -33), Vector2(-9, -24),
			Color("8caaa9"), Color("446677"))
	block.quad(Vector2(-21, -34), Vector2(-9, -24), Vector2(-5, 26), Vector2(-19, 12),
			Color("365866"), Color("142e41"))
	block.quad(Vector2(-9, -24), Vector2(19, -33), Vector2(16, 10), Vector2(-5, 26),
			Color("193040"), Color("0e1f32"))
	block.quad(Vector2(-5, 26), Vector2(16, 10), Vector2(7, 24), Vector2(-2, 30),
			Color("295061"), Color("101d2d"))
	block.stroke(Vector2(-21, -34), Vector2(7, -42), 1.6, Color("b9d8d1"))
	block.stroke(Vector2(-9, -24), Vector2(-5, 26), 1.3, Color("73958b"), 0.25)
	block.stroke(Vector2(-9, -19), Vector2(19, -28), 3.0, Color("95764d"))
	block.stroke(Vector2(-8, -20), Vector2(19, -29), 1.0, Color("dac28a"))
	block.trace(PackedVector2Array([Vector2(-2, 10), Vector2(-3, -11), Vector2(12, -16),
			Vector2(11, -3), Vector2(5, 0), Vector2(5, -6)]), 1.8, Color("77998a"))
	block.trace(PackedVector2Array([Vector2(17, 1), Vector2(8, 8), Vector2(9, 12),
			Vector2(1, 17)]), 1.6, Color("071623"))
	block.trace(PackedVector2Array([Vector2(-19, -1), Vector2(-7, 4), Vector2(0, 3),
			Vector2(5, 8), Vector2(9, 8)]), 1.5, Color("0a1b2b"))
	block.stroke(Vector2(-19, 0), Vector2(-7, 5), 1.0, Color("86aaaa"), 0.2)
	block.quad(Vector2(-12, 28), Vector2(-3, 35), Vector2(-8, 47), Vector2(-16, 37),
			Color("436271"), Color("132637"))
	block.quad(Vector2(8, 34), Vector2(16, 29), Vector2(14, 36), Vector2(10, 40),
			Color("617b80"), Color("162534"))
	block.quad(Vector2(-30, 19), Vector2(-23, 15), Vector2(-25, 23), Vector2(-27, 25),
			Color("759299"), Color("172f40"))
	block.quad(Vector2(2, 52), Vector2(8, 48), Vector2(7, 55), Vector2(5, 59),
			Color("456775"), Color("173245"))
	return block.bake()


func _build_fragment() -> ArrayMesh:
	var piece: Layer = Layer.new()
	piece.quad(Vector2(-24, -20), Vector2(15, -32), Vector2(23, -22), Vector2(-7, -9),
			Color("749490"), Color("2d505e"))
	piece.quad(Vector2(-24, -20), Vector2(-7, -9), Vector2(-4, 36), Vector2(-19, 11),
			Color("395a68"), Color("101d2e"))
	piece.quad(Vector2(-7, -9), Vector2(23, -22), Vector2(14, 15), Vector2(-4, 36),
			Color("112538"), Color("1f3b4b"))
	piece.stroke(Vector2(-7, -4), Vector2(21, -16), 4.0, Color("a69166"))
	piece.quad(Vector2(17, 20), Vector2(31, 14), Vector2(26, 26), Vector2(18, 31),
			Color("325063"), Color("0d2234"))
	return piece.bake()


func _float_stones(c: CanvasItem, t: float, dusk: bool) -> void:
	var tint: Color = Color("ffb3a4be") if dusk else Color("ffffffba")
	for item: Vector4 in FORMATION:
		var center: Vector2 = Vector2(item.x, item.y + sin(t * 0.64 + item.x) * 4.0)
		var angle: float = item.w + 0.028 * sin(t * 0.43 + item.y)
		var pose: Transform2D = Transform2D(angle, Vector2.ONE * item.z, 0.0, center)
		sink.draw_mesh(_tablet if item.z > 0.5 else _fragment, null, pose, tint)


func _motes(c: CanvasItem, t: float, dusk: bool) -> void:
	var amber: Color = Color("ff9468") if dusk else Color("f6d693")
	var silver: Color = Color("b5e3dc")
	for index in 22:
		var offset: float = float(index)
		var age: float = fposmod(t * (0.043 + 0.008 * (index % 5)) + offset * 0.382, 1.0)
		var point: Vector2 = Vector2(55.0 + offset * 54.0 + 52.0 * age + 12.0 * sin(offset + t * 0.8),
				510.0 - age * (125.0 + 58.0 * sin(offset * 4.3)))
		var tint: Color = silver if index % 3 == 0 else amber
		sink.draw_line(point, point + Vector2(2.2, -0.9), Color(tint, 0.6 * sin(PI * age)), 1.65, true)


func _disc(angle: float, radius: float = 1.0) -> Vector2:
	return CENTER + Vector2.from_angle(angle) * RADII * radius


func _build_terrace() -> void:
	var rock: Layer = Layer.new()
	var jade: Layer = Layer.new()
	var metal: Layer = Layer.new()
	for index in 96:
		var angle: float = STEP * index
		var left: Vector2 = _disc(angle + STEP)
		var right: Vector2 = _disc(angle)
		var back_left: Vector2 = _disc(-angle - STEP)
		var back_right: Vector2 = _disc(-angle)
		rock.quad(back_left, back_right, right, left, Color("b3f0bf"), Color("97c5b4"))
		rock.quad(left, right, Vector2(right.x, 720), Vector2(left.x, 720),
				Color("6a898d"), Color("213246"))
		jade.quad(left + Vector2(0, 17), right + Vector2(0, 17),
				right + Vector2(0, 36), left + Vector2(0, 36), Color("06111bed"), Color("08172600"))
		_lip(metal, left, right, angle)
	for index in 192:
		var angle: float = STEP * index
		var shade: float = 0.49 - 0.35 * sin(angle) + 0.14 * cos(floorf((index + 6) / 12.0) * 4.2)
		var patina: Color = Color("1e494fbf").lerp(Color("5b998eaa"), shade)
		_band(jade, angle, 0.0, 0.30, Color("538980ad"), Color("356a65ac"))
		_band(jade, angle, 0.30, 0.66, patina.darkened(0.12), patina)
		_band(jade, angle, 0.66, 0.91, patina.darkened(0.21), patina.lightened(0.06))
		_band(metal, angle, 0.91, 0.94, Color("203d3e"), Color("94774b"))
		_band(metal, angle, 0.94, 0.98, Color("1c3536"), Color("495550"))
		_band(metal, angle, 0.98, 1.0, Color("80623f"), Color("bd9a68"))
		metal.stroke(_disc(angle, 0.998), _disc(angle + STEP, 0.998), 1.25, Color("ffe0a4ae"))
		if index % 12 == 6:
			metal.stroke(_disc(angle, 0.912), _disc(angle, 0.98), 2.2, Color("c9ac73b0"))
		if index % 12 < 10:
			metal.stroke(_disc(angle, 0.289), _disc(angle + STEP, 0.289), 1.25, Color("e1c08196"))
			jade.stroke(_disc(angle, 0.65), _disc(angle + STEP, 0.65), 1.2, Color("93c6afa3"))
	for index in 16:
		_carve_tile(jade, STEP * 12.0 * index, index)
	for index in range(1, 35):
		_fret(metal, PI * index / 36.0, PI / 36.0)
	jade.glow(Vector2(434, 536), Vector2(241, 25), Color("b4edd644"))
	jade.glow(Vector2(395, 557), Vector2(166, 12), Color("89daca26"))
	jade.wash(622, 720, Color("07152200"), Color("050d19ec"))
	_foundation = rock.bake(Vector2(0, 498), Vector2(1280, 222))
	_jade = jade.bake()
	_bronze = metal.bake()


func _band(layer: Layer, angle: float, inside: float, outside: float, inner: Color, outer: Color) -> void:
	layer.quad(_disc(angle, inside), _disc(angle + STEP, inside),
			_disc(angle + STEP, outside), _disc(angle, outside), inner, outer)


func _carve_tile(jade: Layer, angle: float, index: int) -> void:
	var joint: float = angle + STEP * 6.0
	var chip: float = sin(index * 7.7 + 0.6) * 0.035
	var start: Vector2 = _disc(joint, 0.92)
	var corner: Vector2 = _disc(joint + chip, 0.79)
	var bend: Vector2 = _disc(joint - chip * 0.4, 0.75)
	var end: Vector2 = _disc(joint + chip * 0.7, 0.66)
	var split: PackedVector2Array = PackedVector2Array([start, corner, bend, end])
	for point in range(1, split.size()):
		jade.stroke(split[point - 1] + Vector2.DOWN, split[point] + Vector2.DOWN, 2.5, Color("90d5be88"))
	jade.trace(split, 2.1, Color("0c222edc"))
	if index % 3 != 0:
		jade.stroke(corner, _disc(joint - 0.067, 0.77), 1.6, Color("102936"), 0.0)
		jade.stroke(end, _disc(joint + chip * 2.1, 0.47), 2.2, Color("112c35"), 0.1)
	if index % 2 == 0:
		var curl: PackedVector2Array = PackedVector2Array([
			_disc(angle, 0.35), _disc(angle + 0.13, 0.41), _disc(angle + 0.22, 0.52),
			_disc(angle + 0.30, 0.58), _disc(angle + 0.41, 0.60), _disc(angle + 0.54, 0.58),
			_disc(angle + 0.63, 0.51), _disc(angle + 0.60, 0.44), _disc(angle + 0.50, 0.42),
			_disc(angle + 0.42, 0.48), _disc(angle + 0.47, 0.53), _disc(angle + 0.52, 0.51)
		])
		jade.trace(curl, 3.1, Color("1234379c"))
		jade.trace(curl, 1.45, Color("a5d3b894"))


func _lip(metal: Layer, left: Vector2, right: Vector2, angle: float) -> void:
	var glint: float = 0.5 + 0.5 * cos(angle * 9.0 + 1.1)
	var brass: Color = Color("896339").lerp(Color("e1bd7a"), glint)
	var down: Vector2 = Vector2.DOWN
	metal.quad(left, right, right + down * 3, left + down * 3, brass, Color("583e28"))
	metal.quad(left + down * 3, right + down * 3, right + down * 14, left + down * 14,
			Color("13222a"), Color("333831"))
	metal.quad(left + down * 14, right + down * 14, right + down * 17, left + down * 17,
			brass, Color("4c3326"))


func _fret(metal: Layer, angle: float, span: float) -> void:
	var path: PackedVector2Array = PackedVector2Array([
		_disc(angle) + Vector2(0, 12), _disc(angle + span * 0.22) + Vector2(0, 12),
		_disc(angle + span * 0.22) + Vector2(0, 5), _disc(angle + span * 0.86) + Vector2(0, 5),
		_disc(angle + span * 0.86) + Vector2(0, 12), _disc(angle + span * 0.45) + Vector2(0, 12),
		_disc(angle + span * 0.45) + Vector2(0, 8.5), _disc(angle + span * 0.67) + Vector2(0, 8.5)
	])
	metal.trace(path, 1.35, Color("c6a268c7"))

var sink = preload("res://render_sink.gd").new()
