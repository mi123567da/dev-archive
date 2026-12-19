extends Node2D

const SKY: Texture2D = preload("res://assets/map/huashan-hd/mountain-sky.png")
const PEAKS: Texture2D = preload("res://assets/map/huashan-hd/mountain-far-bg.png")
const PINES: Texture2D = preload("res://assets/map/huashan-hd/mountain-mid-bg.png")
const EAST: Texture2D = preload("res://assets/map/districts_v2/east-golden-far.png")
const MIST: Texture2D = preload("res://assets/map/foothill-courtyard/silver-mist.png")
const GROVE: Texture2D = preload("res://maps/trail_design/east_wind/grove.png")
const SILK: Texture2D = preload("res://maps/trail_design/east_wind/pennant.png")
const POST: Texture2D = preload("res://assets/map/west-forge/old-post.png")
const BEAM: Texture2D = preload("res://assets/map/west-forge/smoked-beam.png")
const ROCK: Texture2D = preload("res://assets/map/mossy-cavern/variants/biomes/foothill/stone-fill.png")
const CRAG: Texture2D = preload("res://assets/map/mossy-cavern/variants/biomes/foothill/column.png")
const FIELD := Rect2(-800, -704, 2480, 2144)
const CENTER := 440.0

var sword_room := false
var _layers: Array[Layer] = []


class Layer:
	var texture: Texture2D
	var mesh := ArrayMesh.new()
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	var coords := PackedVector2Array()
	var indices := PackedInt32Array()

	func quad(first: Vector2, second: Vector2, third: Vector2, fourth: Vector2,
			start: Color, finish: Color, uv: Rect2 = Rect2(0, 0, 1, 1)) -> void:
		var base: int = vertices.size()
		vertices.append(first)
		vertices.append(second)
		vertices.append(third)
		vertices.append(fourth)
		colors.append(start)
		colors.append(start)
		colors.append(finish)
		colors.append(finish)
		if texture != null:
			coords.append(uv.position)
			coords.append(Vector2(uv.end.x, uv.position.y))
			coords.append(uv.end)
			coords.append(Vector2(uv.position.x, uv.end.y))
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 3)

	func panel(area: Rect2, top: Color, bottom: Color, uv: Rect2 = Rect2(0, 0, 1, 1)) -> void:
		quad(area.position, Vector2(area.end.x, area.position.y), area.end,
				Vector2(area.position.x, area.end.y), top, bottom, uv)

	func stroke(start: Vector2, finish: Vector2, width: float, tip: float, ink: Color) -> void:
		var normal: Vector2 = (finish - start).orthogonal().normalized() * 0.5
		quad(start - normal * width, start + normal * width, finish + normal * tip,
				finish - normal * tip, ink, ink)

	func glow(at: Vector2, radii: Vector2, tint: Color) -> void:
		var last: Vector2 = at + Vector2(radii.x, 0)
		for step in range(1, 33):
			var point: Vector2 = at + Vector2.from_angle(TAU * step / 32.0) * radii
			quad(at, at, last, point, tint, Color(tint, 0.0))
			last = point

	func bake() -> void:
		var data: Array = []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = vertices
		data[Mesh.ARRAY_COLOR] = colors
		data[Mesh.ARRAY_INDEX] = indices
		if texture != null:
			data[Mesh.ARRAY_TEX_UV] = coords
		mesh.set_meta("raw",data)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		vertices = PackedVector2Array()
		colors = PackedColorArray()
		coords = PackedVector2Array()
		indices = PackedInt32Array()


func _layer(texture: Texture2D = null) -> Layer:
	var layer := Layer.new()
	layer.texture = texture
	_layers.append(layer)
	return layer


func _draw() -> void:
	if _layers.is_empty():
		_valley()
		_foundation()
		_branches()
		_pavilion()
		_ornaments()
		for layer: Layer in _layers:
			layer.bake()
	for layer: Layer in _layers:
		sink.draw_mesh(layer.mesh, layer.texture)


func _panorama(layer: Layer, area: Rect2, top: Color, bottom: Color) -> void:
	var origin: float = area.position.x
	var extent: float = area.size.x
	if sword_room:
		origin = CENTER * 2.0 - area.end.x
	var left: float = origin - FIELD.position.x
	var right: float = FIELD.end.x - origin - extent
	var direction: float = -1.0 if sword_room else 1.0
	var start: float = 1.0 if sword_room else 0.0
	var limit: float = 0.20 if layer.texture == SKY else 1.0
	var spans: Array[Vector4] = [
		Vector4(origin, extent, start, direction),
		Vector4(origin, -left, start, direction * minf(left / extent, limit)),
		Vector4(origin + extent, right, start + direction, -direction * minf(right / extent, limit))
	]
	var sky_layer: bool = layer.texture == SKY
	var skip: float = 112.0 if sky_layer else area.size.y * 0.23
	var height: float = 680.0 - area.position.y - skip
	for span: Vector4 in spans:
		if sky_layer:
			layer.panel(Rect2(span.x, area.position.y, span.y, skip), Color(top, 0.0), top,
					Rect2(span.z, 0, span.w, skip / area.size.y))
		layer.panel(Rect2(span.x, area.position.y + skip, span.y, height), top, bottom,
				Rect2(span.z, skip / area.size.y, span.w, height / area.size.y))


func _valley() -> void:
	var sky: Layer = _layer(SKY)
	sky.panel(FIELD, Color("7095ac"), Color("405761"), Rect2(0, 0, 0.615, 1))
	_panorama(sky, Rect2(-522, 32, 1536, 1024), Color("ffffed"), Color("d5f4d3"))
	var light: Layer = _layer()
	var moon := Vector2(308 if sword_room else 572, 223)
	var haze: Color = Color("63bdb3") if sword_room else Color("ffc588")
	light.panel(Rect2(-800, -160, 2480, 311), Color("13244200"), Color(haze, 0.10))
	light.panel(Rect2(-800, 151, 2480, 273), Color(haze, 0.10), Color(haze, 0.34))
	light.panel(Rect2(-800, 424, 2480, 210), Color(haze, 0.34), Color(haze, 0.0))
	light.glow(moon, Vector2(242, 203), Color(haze, 0.18))
	light.glow(moon, Vector2(87, 87), Color("fff5cc38"))
	var peaks: Layer = _layer(PEAKS)
	_panorama(peaks, Rect2(-370, 33, 1215, 810), Color("cbeccef5"), Color("acd1b9df"))
	var clouds: Layer = _layer(MIST)
	clouds.panel(Rect2(moon.x - 308, 233, 534, 91), Color("fbf4da8a"), Color("edfef666"))
	clouds.panel(Rect2(-377, 283, 1060, 176), Color("ffecd1bd"), Color("b1d8e2ac"))
	clouds.panel(Rect2(1185, 343, -868, 192), Color("bde6edb6"), Color("f9dfb991"))
	var ridge: Layer = _layer(PINES if sword_room else EAST)
	var summit: Color = Color("aff7dd") if sword_room else Color("ffedbd")
	_panorama(ridge, Rect2(-133, 50, 1146, 764), summit, Color("7a949e"))
	var veil: Layer = _layer()
	var dusk: Color = Color("2551636e") if sword_room else Color("343d5064")
	veil.panel(Rect2(-800, 310, 2480, 155), Color("45728400"), dusk)
	veil.panel(Rect2(-800, 465, 2480, 215), dusk, Color("112937"))
	veil.panel(Rect2(-800, 680, 2480, 310), Color("112937"), Color("0c2030"))
	veil.panel(Rect2(-800, 990, 2480, 450), Color("0c2030"), Color("08182a7a"))
	veil.glow(Vector2(CENTER, 522), Vector2(476, 161), Color("6eacb520"))
	var abyss: Layer = _layer(PINES)
	abyss.panel(Rect2(-800, 230, 2480, 1210), Color("749b93da"), Color("243747"),
			Rect2(0, 410.0 / 1653.0, 1, 1210.0 / 1653.0))
	var spray: Layer = _layer(MIST)
	spray.panel(Rect2(-500, 407, 893, 174), Color("bbd7cfab"), Color("6c9eaa91"))
	spray.panel(Rect2(1250, 454, -1085, 194), Color("93c7cb99"), Color("688e9c53"))
	spray.panel(Rect2(-267, 873, 1355, 449), Color("c2d8cd87"), Color("5786ac99"))


func _foundation() -> void:
	var cliffs: Layer = _layer(CRAG)
	for side: float in [-1.0, 1.0]:
		cliffs.panel(Rect2(CENTER + side * 469, 749, side * 411, 745),
				Color("598095"), Color("142d48"))
		var spur: float = CENTER + side * 524
		var crest: float = 551.0 if side < 0.0 else 495.0
		cliffs.panel(Rect2(spur, crest, side * 290, 378), Color("73929c"), Color("324960"),
				Rect2(0, 0, 1, 0.65))
		cliffs.panel(Rect2(spur, crest + 378, side * 290, 204), Color("324960"), Color("14273800"),
				Rect2(0, 0.65, 1, 0.35))
		cliffs.panel(Rect2(CENTER + side * 286, 729, side * 359, 775),
				Color("546872"), Color("162e3d"))
	var stone: Layer = _layer(ROCK)
	var edge := PackedVector3Array([
		Vector3(-124, 743, 1030), Vector3(79, 703, 973), Vector3(191, 703, 876),
		Vector3(344, 703, 827), Vector3(486, 703, 844), Vector3(650, 703, 814),
		Vector3(775, 703, 904), Vector3(1004, 743, 1037)
	])
	for index in range(1, edge.size()):
		var start: Vector3 = edge[index - 1]
		var last: Vector3 = start
		var step: float = 0.182 if index % 2 == 1 else -0.182
		var offset: float = 0.045 if step > 0 else 0.955
		for chip in range(1, 6):
			var point: Vector3 = start.lerp(edge[index], chip * 0.2)
			if chip < 5:
				point.z += 11.0 * sin(point.x * 0.07) + 7.0 * sin(point.x * 0.13)
			stone.quad(Vector2(last.x, last.y), Vector2(point.x, point.y),
					Vector2(point.x, point.z), Vector2(last.x, last.z),
					Color("62737c"), Color("263645"), Rect2(offset, 0.09, step, 0.83))
			offset += step
			last = point
	var water: Layer = _layer()
	water.panel(Rect2(-10, 702, 900, 58), Color("040b12da"), Color("04101b00"))
	water.glow(Vector2(451, 828), Vector2(416, 86), Color("08121ed9"))
	_spring(water, Vector2(-222, 608), 439, 15)
	_spring(water, Vector2(1099, 558), 545, -23)
	_spring(water, Vector2(166, 826), 367, 7)
	_spring(water, Vector2(671, 814), 281, -4)
	var spray: Layer = _layer(MIST)
	for side: float in [-1.0, 1.0]:
		spray.panel(Rect2(CENTER + side * 309, 788, side * 910, 344),
				Color("abc6be68"), Color("5f899ba6"))
		spray.panel(Rect2(CENTER + side * 810, 979, -side * 1075, 388),
				Color("85b4bd5b"), Color("618391a1"))


func _spring(water: Layer, source: Vector2, drop: float, drift: float) -> void:
	var base: Vector2 = source + Vector2(drift, drop)
	water.glow(source.lerp(base, 0.46), Vector2(44, drop * 0.56), Color("8accda28"))
	water.glow(base, Vector2(149, 53), Color("9acdd331"))
	for strand in range(7):
		var offset := Vector2(1.7 * strand - 6.0, 8 * (strand % 3))
		var start: Vector2 = source + offset
		var bend: Vector2 = start + Vector2(drift * 0.58, drop * (0.13 + 0.047 * strand))
		var end: Vector2 = base + offset * 2.5
		var width: float = 0.5 + 0.4 * (strand % 4)
		water.stroke(start, bend, 0.1, width, Color("bde7e92e"))
		water.quad(bend, bend + Vector2(width, 0), end + Vector2(7, 0), end,
				Color("bde7e92e"), Color("96bcda00"))


func _branches() -> void:
	var bark: Layer = _layer()
	var needles: Layer = _layer(GROVE)
	for side: float in [-1.0, 1.0]:
		var near_side: bool = (side > 0.0) == sword_room
		var scale_factor: float = 1.0 if near_side else 0.73
		var root := Vector2(CENTER + side * 517, 522 if near_side else 462)
		var axis := Vector2(-side * scale_factor, scale_factor)
		var limb := PackedVector2Array([
			Vector2.ZERO, Vector2(59, -63), Vector2(106, -72), Vector2(134, -93),
			Vector2(145, -111), Vector2(172, -115), Vector2(189, -125), Vector2(209, -123),
			Vector2(223, -118), Vector2(256, -125), Vector2(269, -141), Vector2(284, -151)
		])
		for index in range(1, limb.size()):
			var start: Vector2 = root + limb[index - 1] * axis
			var end: Vector2 = root + limb[index] * axis
			var width: float = (13 - index) * 2.3 * scale_factor
			var overlap: Vector2 = (end - start).normalized() * width * 0.21
			bark.stroke(start - overlap, end + overlap, width, width - 1.5, Color("12202a"))
			bark.stroke(start - Vector2(0, width * 0.28), end - Vector2(0, width * 0.23),
					width * 0.17, 0.6, Color("786f5ead"))
			bark.stroke(start + overlap, end - Vector2(2, width * 0.18),
					width * 0.17, 0.3, Color("4b4844"))
		_twig(bark, needles, root + limb[4] * axis, axis, Vector2(9, -49), 0.87)
		_twig(bark, needles, root + limb[6] * axis, axis, Vector2(27, -60), 0.64)
		_twig(bark, needles, root + limb[8] * axis, axis, Vector2(43, 3), 0.67)
		_twig(bark, needles, root + limb[11] * axis, axis, Vector2(17, -4), 0.53)
		needles.panel(Rect2(root.x + side * 15, 330 if side < 0 else 270, side * 464, 317),
				Color("6c888daa") if sword_room else Color("ba9c8dc2"), Color("2b465af5"))


func _twig(bark: Layer, needles: Layer, start: Vector2, axis: Vector2,
		reach: Vector2, spread: float) -> void:
	var joint: Vector2 = start + (reach * 0.55 + Vector2(-6, 6)) * axis
	var tip: Vector2 = start + reach * axis
	bark.stroke(start, joint, 6.5 * spread, 4.1 * spread, Color("14202b"))
	bark.stroke(joint, tip, 4.5 * spread, 2.0, Color("192736"))
	var size: Vector2 = GROVE.get_size()
	var tint: Color = Color("bfdabb") if sword_room else Color("dfd6af")
	for crop: Rect2 in [Rect2(77, 94, 93, 43), Rect2(170, 106, 38, 39), Rect2(208, 120, 32, 25)]:
		var corner: Vector2 = tip + (crop.position - Vector2(138, 135)) * axis * spread
		needles.panel(Rect2(corner, crop.size * axis * spread), tint, Color("374d54"),
				Rect2(crop.position / size, crop.size / size))


func _pavilion() -> void:
	var posts: Layer = _layer(POST)
	var stone: Layer = _layer(ROCK)
	var patina: Layer = _layer()
	for side: float in [-1.0, 1.0]:
		var wall: float = CENTER + side * 475.0
		_column(posts, stone, patina, wall - side * 68.0, -side * 27.0, 655.0)
		_column(posts, stone, patina, wall + side * 61.0, side * 19.0, 762.0)
		patina.panel(Rect2(wall - 45, 85, 90, 92), Color("14212b"), Color("26333a"))
	_roof()
	var brackets: Layer = _layer(BEAM)
	var trim: Layer = _layer()
	for side: float in [-1.0, 1.0]:
		var wall: float = CENTER + side * 475.0
		_brace(brackets, trim, Vector2(wall - side * 62, 275), Vector2(-side, 1))
		_brace(brackets, trim, Vector2(wall + side * 55, 253), Vector2(side * 0.86, 1.19))
		_jamb(trim, wall, 160 if side < 0.0 else 120, 740 if side < 0.0 else 520)


func _jamb(trim: Layer, center: float, top: float, bottom: float) -> void:
	var edge: Color = Color("8faeaa") if sword_room else Color("b39767")
	for side: float in [-1.0, 1.0]:
		var cap := Vector2(center + side * 45, top)
		var heel := Vector2(cap.x, bottom)
		var bevel := Vector2(side * 7, 0)
		trim.quad(cap, heel, heel + bevel, cap + bevel, Color("26333a"), Color("101823"))
		trim.stroke(cap + bevel, heel + bevel, 1.8, 0.65, Color(edge, 0.58))
		var corner := Vector2(center + side * 54, bottom + 2)
		var inner := Vector2(center, bottom + 14)
		trim.quad(Vector2(center, bottom), heel, corner + Vector2(0, 12), inner,
				Color("26333a"), Color("192832"))
		trim.stroke(inner - Vector2(0, 3), corner + Vector2(0, 8), 0.6, 2.3, edge)
		trim.stroke(corner, corner + Vector2(-side * 8, 22), 8, 1, Color("705d40"))
	trim.panel(Rect2(center - 54, top - 14, 108, 14), Color("101b25"), Color("26333a"))
	trim.panel(Rect2(center - 56, top - 15, 112, 3), edge, Color("3b423c"))
	trim.panel(Rect2(center - 44, bottom + 14, 88, 34), Color("081724ac"), Color("09172400"))


func _column(posts: Layer, stone: Layer, patina: Layer, center: float, radius: float,
		foot: float) -> void:
	var base: float = foot - 67.0
	var wood: Color = Color("87999f") if sword_room else Color("c58c6a")
	posts.panel(Rect2(center - radius, 89, radius * 2, base - 89), wood, Color("80645d"))
	var axis := Vector2(radius, 0)
	var top := Vector2(center, 96)
	var bottom := Vector2(center, base)
	patina.quad(top - axis, bottom - axis, bottom + axis * 0.54, top + axis * 0.54,
			Color("081425f5"), Color("11243268"))
	patina.quad(top + axis * 0.54, bottom + axis * 0.54, bottom + axis, top + axis,
			Color("aa72531e"), Color("0d1e29cf"))
	patina.stroke(top + axis * 0.88, bottom + axis * 0.88, 2.1, 0.5, Color("ddbb8280"))
	patina.panel(Rect2(center - radius, 177, radius * 2, 171), Color("040c16ee"), Color("121a2600"))
	for band: float in [253.0, base - 23.0]:
		patina.panel(Rect2(center - radius, band, radius * 2, 16),
				Color("5e5341"), Color("14202b"))
		patina.panel(Rect2(center - radius, band + 2, radius * 2, 2),
				Color("caad72"), Color("60503d"))
		patina.stroke(Vector2(center, band + 14), Vector2(center + radius, band + 14),
				0.3, 1.6, Color("b8b18c"))
	stone.quad(bottom - axis, bottom + axis, bottom + Vector2(radius * 1.49, 67),
			bottom + Vector2(-radius * 1.49, 67), Color("99acaf"), Color("506477"),
			Rect2(0.12, 0.14, 0.65, 0.7))
	for step in range(3):
		var offset: float = step * 12.0
		var half: float = radius * (1.09 + 0.14 * step)
		patina.quad(bottom + Vector2(-half, offset), bottom + Vector2(half, offset),
				bottom + Vector2(half * 1.08, offset + 11),
				bottom + Vector2(-half * 1.08, offset + 11), Color("4b6069c6"), Color("0c1825f8"))


func _roof() -> void:
	var tiles: Layer = _layer(ROCK)
	var rafters: Layer = _layer(BEAM)
	var carving: Layer = _layer()
	var rim: Color = Color("92bfaf") if sword_room else Color("d1a765")
	for side: float in [-1.0, 1.0]:
		var crest := Vector2(CENTER, -379)
		var lip := Vector2(CENTER, -46)
		var arch := Vector2(CENTER, 101)
		var vine: Vector2 = arch - Vector2(0, 22)
		for step in range(1, 33):
			var ratio: float = step / 32.0
			var sweep: float = pow(ratio, 6.0)
			var ridge := Vector2(CENTER + side * 543 * ratio, -379 - 69 * sweep)
			var eave := Vector2(CENTER + side * 942 * ratio, -46 - 214 * sweep)
			var end := Vector2(CENTER + side * 863 * ratio,
					101 + 53 * pow(sin(PI * ratio), 2.0) - 194 * sweep)
			var along := Rect2((step - 1) / 32.0, 0.0, 1.0 / 32.0, 1.0)
			tiles.quad(crest, ridge, eave, lip, Color("526e7b"), Color("273944"),
					Rect2(0.05 + along.position.x * 0.9, 0.05, 0.9 / 32.0, 0.9))
			rafters.quad(lip, eave, end, arch, Color("2c3d47"), Color("796555"), along)
			carving.stroke(ridge, eave, 6.0, 13.0, Color("0c1928bb"))
			carving.stroke(ridge - Vector2(side * 2, 0), eave - Vector2(side * 5, 0),
					1.3, 3.2, Color("64879973"))
			carving.stroke(crest, ridge, 21, 21, Color("112535"))
			carving.stroke(crest - Vector2(0, 7), ridge - Vector2(0, 7), 4, 4, Color("71939a"))
			carving.stroke(lip, eave, 24, 24, Color("0c1824"))
			carving.stroke(lip - Vector2(0, 9), eave - Vector2(0, 9), 2, 3, rim)
			var upper: Vector2 = arch - Vector2(0, 43)
			var next: Vector2 = end - Vector2(0, 43)
			carving.stroke(eave, next, 16.0, 12.0, Color("09151ea7"))
			carving.stroke(eave + Vector2(side * 8, 0), next + Vector2(side * 6, 0),
					2.5, 1.3, Color("99795962"))
			carving.quad(upper, next, end, arch, Color("0a1823dd"), Color("12303094"))
			carving.stroke(upper, next, 9, 9, Color("0b1822"))
			carving.stroke(upper + Vector2(0, 6), next + Vector2(0, 6), 2, 2, Color(rim, 0.51))
			carving.stroke(arch, end, 9, 9, Color("06141e"))
			carving.stroke(arch - Vector2(0, 6), end - Vector2(0, 6), 2, 2, Color(rim, 0.83))
			var bud: Vector2 = end - Vector2(0, 22 + 6 * sin(step * PI * 0.5))
			var leaf: Vector2 = vine.lerp(bud, 0.56)
			var bend: float = 6.0 if step % 4 < 2 else -6.0
			carving.stroke(vine, bud, 1.2, 1.2, Color(rim, 0.37))
			carving.stroke(vine, leaf + Vector2(0, bend), 0.5, 4.2, Color(rim, 0.54))
			carving.stroke(leaf + Vector2(0, bend), bud, 4.2, 0.4, Color(rim, 0.54))
			vine = bud
			crest = ridge
			lip = eave
			arch = end
		for tip: Vector2 in [crest, lip]:
			var curl: Vector2 = tip + Vector2(side * 22, -17)
			var point: Vector2 = tip + Vector2(side * 29, -48)
			carving.stroke(tip, curl, 22, 14, Color("142630"))
			carving.stroke(curl, point, 16, 0.5, Color("142630"))
			carving.stroke(tip - Vector2(0, 6), curl, 3.2, 2.0, rim)
			carving.stroke(curl, point, 2.0, 0.3, rim)


func _brace(wood: Layer, trim: Layer, anchor: Vector2, axis: Vector2) -> void:
	var gold: Color = Color("a3bba2") if sword_room else Color("cca565")
	var start: Vector2 = anchor
	var outer: Vector2 = anchor + axis * Vector2(27, 0)
	for step in range(1, 13):
		var ratio: float = step / 12.0
		var end: Vector2 = anchor + Vector2.ZERO.bezier_interpolate(Vector2(6, -71),
				Vector2(84, -33), Vector2(167, -150), ratio) * axis
		var edge: Vector2 = end + Vector2(27 - 11 * ratio, 8 * sin(ratio * PI)) * axis
		wood.quad(start, outer, edge, end, Color("ae9173"), Color("927761"),
				Rect2((step - 1) / 12.0, 0, 1.0 / 12.0, 1))
		trim.stroke(start, end, 4, 4, Color("141c25"))
		trim.stroke(outer, edge, 4, 4, Color("101b22"))
		trim.stroke(outer - Vector2(5, 3) * axis, edge - Vector2(5, 3) * axis,
				1.5, 1.4, Color(gold, 0.76))
		start = end
		outer = edge
	for tier in range(3):
		var reach: float = 52.0 + 31.0 * tier
		var corner: Vector2 = anchor + Vector2(-68, -71 - tier * 26) * axis
		var nose: Vector2 = corner + Vector2(68 + reach, -4) * axis
		wood.quad(corner, nose - Vector2(0, 8), nose + Vector2(-7, 19) * axis,
				corner + Vector2(0, 25) * axis, Color("8c7158"), Color("3f4149"))
		trim.stroke(corner, nose - Vector2(0, 8), 4.0, 6.0, Color("0e1c25"))
		trim.stroke(nose - Vector2(15, 4) * axis, nose - Vector2(0, 8), 1.0, 4.0, gold)
		trim.stroke(nose - Vector2(6, 6) * axis, nose + Vector2(-10, 17) * axis,
				2.5, 1.5, Color(gold, 0.71))


func _ornaments() -> void:
	var bronze: Layer = _layer()
	var silk: Layer = bronze if sword_room else _layer(SILK)
	for side: float in [-1.0, 1.0]:
		var cord := Vector2(CENTER + side * 303, 156)
		var end: Vector2 = cord + Vector2(0, 42 if side < 0.0 else 28)
		var outer := Vector2(CENTER + side * 654, 91)
		bronze.stroke(outer, outer + Vector2(0, 115), 2.8, 1.7, Color("927552"))
		_bell(bronze, outer + Vector2(0, 115), Vector2(-side, 1) * 0.92)
		if sword_room:
			bronze.stroke(cord, end, 2.8, 1.6, Color("bda974"))
			_bell(bronze, end, Vector2(-side, 1) * 1.32)
		else:
			for offset: float in [-19.0, 19.0]:
				bronze.stroke(cord, end + Vector2(offset, 4), 2, 1, Color("bd9967"))
			silk.panel(Rect2(end.x + side * 40, end.y, -side * 129, 118),
					Color("f9dcad"), Color("9d826f"))


func _bell(bronze: Layer, apex: Vector2, axis: Vector2) -> void:
	var jade: Color = Color("96d3c7") if sword_room else Color("bc6745")
	var lip: Vector2 = apex + Vector2(0, 30) * axis
	for side: float in [-1.0, 1.0]:
		var edge := Vector2(side * axis.x, axis.y)
		var shoulder: Vector2 = apex + Vector2(10, 7) * edge
		var skirt: Vector2 = apex + Vector2(11, 21) * edge
		var rim: Vector2 = lip + Vector2(16, 0) * edge
		var tint: Color = Color("ae8e56") if side > 0.0 else Color("535442")
		var waist: Vector2 = apex + Vector2(0, 21) * edge
		bronze.quad(apex, shoulder, skirt, waist, Color("143337"), tint)
		bronze.quad(waist, skirt, rim, lip, tint, Color("283932"))
		bronze.stroke(shoulder, skirt, 2, 0.7, Color("e9cb89"))
		bronze.stroke(waist - Vector2(0, 11), shoulder + Vector2(0, 4), 1, 2, Color("c0a776"))
		bronze.stroke(waist, skirt, 2, 0.5, Color("d5bd7d"))
		bronze.stroke(lip, rim, 4, 7, Color("665838"))
		bronze.stroke(lip - Vector2(0, 2), rim - Vector2(0, 3), 1.5, 2, Color("f1cf8d"))
	bronze.stroke(apex, apex + Vector2(0, 24) * axis, 1.7, 3.6, Color("e7c887"))
	bronze.stroke(lip, lip + Vector2(0, 17) * axis, 1, 1.6, Color("e1bd83"))
	var knot: Vector2 = lip + Vector2(0, 14) * axis
	bronze.stroke(knot, knot + Vector2(1, 8) * axis, 4, 7, jade)
	for strand in range(3):
		var start: Vector2 = knot + Vector2(1, 7) * axis
		for step in range(1, 9):
			var ratio: float = step / 8.0
			var curve: Vector2 = Vector2.ZERO.bezier_interpolate(Vector2(0, 16),
					Vector2(13 + strand * 6, 12), Vector2(8 + strand * 9, 47 - strand * 7), ratio)
			var end: Vector2 = knot + (Vector2(1, 7) + curve) * axis
			bronze.stroke(start, end, 4.5 - 4.0 * ratio, 4.0 - 3.9 * ratio, Color(jade, 0.76))
			start = end

var sink = preload("res://render_sink.gd").new()
