extends RefCounted

const VEINS = preload("res://maps/lotus/veins.gd")
const CHAMBERS = preload("res://maps/lotus/chambers.gd")
const SEED_CLUES := CHAMBERS.CLUES
const PAGE := Rect2(0, 0, 1280, 720)
const ORIGIN := Vector2(146, 98)
const PITCH := Vector2(240, 130)
const INK := Color("091923")
const WHITE := Color("f1f3e6")
const ASH := Color("b0c6cb")
const GOLD := Color("ffcf77")
const JADE := Color("66fff2")
const LOTUS := Color("f6aadc")
const AMBER := Color("ffad63")
const RULE := Color("bca87980")
const REGIONS := {
	"heaven": ["云", "天", Color("a9c8f7"), Vector2(482, 88)],
	"kiln": ["赤", "岩", Color("ed9976"), Vector2(45, 290)],
	"jade": ["青", "涧", Color("74d7ba"), Vector2(495, 289)],
	"dawn": ["朝", "晖", Color("efc887"), Vector2(1235, 293)],
	"abyss": ["幽", "冥", Color("adabef"), Vector2(45, 481)]
}
const SHRINES := {
	"spawn": "山脚", "bow": "弓台", "forge": "炉庭",
	"underworld_portal": "幽冥门", "soul": "魂台", "summit": "山顶"
}
const SIGILS := {"bow": "弓", "axe": "斧", "soul": "魂"}
const SIDES := [-1, 1]
const PEAKS := [
	Vector3(302, 146, -0.72), Vector3(419, 70, 1.04), Vector3(741, 86, -1.23),
	Vector3(964, 124, 1.19), Vector3(1204, 104, -0.94), Vector3(266, 198, -1.4),
	Vector3(455, 141, 1.31), Vector3(726, 223, 1.64), Vector3(1029, 225, -1.56)
]
const MISTS := [
	Vector3(380, 104, 0.86), Vector3(731, 165, -1.57), Vector3(1158, 156, 0.93),
	Vector3(180, 277, -1.3), Vector3(481, 318, 0.97), Vector3(971, 284, -1.52),
	Vector3(300, 407, 1.71), Vector3(657, 422, -1.25)
]
const OFFSETS_AND_RADII := {
	"wind": Vector3(-19, 8, 76), "bridge": Vector3(-36, -6, 102), "summit": Vector3(-42, -8, 85),
	"fire": Vector3(4, -4, 83), "bell": Vector3(-17, -12, 91), "axis": Vector3(-5, 7, 81),
	"arch": Vector3(-3, -6, 96), "sun": Vector3(4, 1, 96),
	"coal": Vector3(-6, 6, 75), "root": Vector3(-1, -10, 91), "fern": Vector3(8, 5, 100),
	"brook": Vector3(9, -7, 101), "falls": Vector3(19, -1, 75),
	"soul": Vector3(16, -6, 90), "lotus": Vector3(-5, 4, 94),
	"pool": Vector3(-9, 0, 102), "pearl": Vector3(-18, -8, 83)
}
const CONTOUR := [
	Vector2(-1, 1), Vector2(-0.94, -11), Vector2(-0.93, -18), Vector2(-0.72, -24),
	Vector2(-0.59, -34), Vector2(-0.48, -30), Vector2(-0.29, -35), Vector2(-0.21, -43),
	Vector2(-0.12, -39), Vector2(0.05, -33), Vector2(0.22, -36), Vector2(0.36, -32),
	Vector2(0.51, -37), Vector2(0.61, -27), Vector2(0.82, -25), Vector2(0.88, -14),
	Vector2(0.96, -9), Vector2(1, 2), Vector2(0.91, 14), Vector2(0.85, 24),
	Vector2(0.63, 27), Vector2(0.45, 36), Vector2(0.19, 31), Vector2(0.04, 36),
	Vector2(-0.18, 32), Vector2(-0.41, 35), Vector2(-0.59, 29), Vector2(-0.81, 25),
	Vector2(-0.9, 17), Vector2(-0.91, 10)
]
const SPIRE := [
	Vector2(-1, 7), Vector2(-0.92, -4), Vector2(-0.88, -20), Vector2(-0.67, -23),
	Vector2(-0.56, -31), Vector2(-0.51, -27), Vector2(-0.26, -31), Vector2(-0.2, -40),
	Vector2(-0.04, -51), Vector2(0.035, -53), Vector2(0.11, -40), Vector2(0.22, -33),
	Vector2(0.38, -36), Vector2(0.55, -29), Vector2(0.67, -33), Vector2(0.84, -22),
	Vector2(0.88, -8), Vector2(1, 6), Vector2(0.86, 16), Vector2(0.8, 23),
	Vector2(0.51, 27), Vector2(0.35, 34), Vector2(0.13, 32), Vector2(-0.04, 35),
	Vector2(-0.32, 34), Vector2(-0.5, 31), Vector2(-0.64, 33), Vector2(-0.86, 23)
]
const BANK := [
	Vector2(-1, -5), Vector2(-0.9, -7), Vector2(-0.84, -15), Vector2(-0.71, -23),
	Vector2(-0.59, -27), Vector2(-0.48, -26), Vector2(-0.35, -32), Vector2(-0.23, -35),
	Vector2(-0.14, -34), Vector2(-0.03, -31), Vector2(0.15, -31), Vector2(0.26, -28),
	Vector2(0.4, -29), Vector2(0.57, -25), Vector2(0.68, -18), Vector2(0.81, -15),
	Vector2(0.89, -8), Vector2(1, -4), Vector2(0.97, 2), Vector2(0.85, 8),
	Vector2(0.8, 20), Vector2(0.64, 25), Vector2(0.39, 28), Vector2(0.19, 34),
	Vector2(-0.08, 32), Vector2(-0.27, 30), Vector2(-0.41, 28), Vector2(-0.56, 28),
	Vector2(-0.74, 24), Vector2(-0.82, 12), Vector2(-0.93, 7)
]

class ChartRoom:
	var key: String
	var title: String
	var verse: String
	var caption: String
	var shrine: bool
	var tint: Color
	var pos: Vector2
	var radius: float
	var phase: float
	var bounds: Rect2
	var shape: PackedVector2Array
	var border: PackedVector2Array
	var ridge: PackedVector2Array
	var ledges: PackedVector2Array

class Trail:
	var start: String
	var finish: String
	var need: String
	var id: String
	var phase: float
	var path: PackedVector2Array

var close_key := "M"
var _font: Font
var _heading: Font
const PEARL_GLOW := Color("fff7cc")
var _guidance: Dictionary = {}
var _route_cache: Array = []
var _route_label := ""
var _clue_sizes: Dictionary[String, int] = {}
var _rooms: Dictionary[String, ChartRoom] = {}
var _trails: Array[Trail] = []
var _counts: PackedStringArray
var _wash: GradientTexture2D = GradientTexture2D.new()
var _last_key: String
var _close_text: String
var _close_size: int
var _star: PackedVector2Array = PackedVector2Array([
	Vector2(0, -11), Vector2(3, -3), Vector2(10, 0), Vector2(3, 3),
	Vector2(0, 11), Vector2(-3, 3), Vector2(-10, 0), Vector2(-3, -3)
])
var _stone: PackedVector2Array = PackedVector2Array([
	Vector2(-11, -6), Vector2(-3, -12), Vector2(8, -10), Vector2(12, 1),
	Vector2(5, 11), Vector2(-6, 10), Vector2(-12, 4), Vector2(-11, -6)
])
var _split: PackedVector2Array = PackedVector2Array([
	Vector2(3, -11), Vector2(-3, -1), Vector2(3, 0), Vector2(-3, 10)
])
var _cloud: PackedVector2Array
var _peak: PackedVector2Array = PackedVector2Array([
	Vector2(-186, 138), Vector2(-132, 101), Vector2(-109, 96), Vector2(-94, 72),
	Vector2(-85, 68), Vector2(-78, 47), Vector2(-68, 44), Vector2(-57, 62),
	Vector2(-42, 48), Vector2(-33, 45), Vector2(-22, 18), Vector2(-16, 16),
	Vector2(-9, 2), Vector2(0, 0), Vector2(6, 12), Vector2(14, 15),
	Vector2(24, 58), Vector2(40, 76), Vector2(53, 67), Vector2(69, 33),
	Vector2(76, 32), Vector2(88, 55), Vector2(93, 82), Vector2(115, 98),
	Vector2(130, 96), Vector2(143, 123), Vector2(182, 144)
])
var _cliff: PackedVector2Array
var _stone_ink: PackedColorArray
var _strokes: PackedVector2Array = PackedVector2Array([
	Vector2(-5, 9), Vector2(-26, 55), Vector2(-24, 48), Vector2(-38, 63),
	Vector2(-11, 39), Vector2(-29, 94), Vector2(2, 13), Vector2(7, 51),
	Vector2(-75, 54), Vector2(-87, 82), Vector2(-81, 79), Vector2(-100, 99),
	Vector2(73, 40), Vector2(57, 85), Vector2(62, 78), Vector2(40, 102)
])
var _waves: PackedVector2Array
var _cartouche: PackedVector2Array = PackedVector2Array([
	Vector2(-13, -25), Vector2(0, -31), Vector2(13, -25),
	Vector2(13, 25), Vector2(0, 31), Vector2(-13, 25)
])
var _cartouche_edge: PackedVector2Array
var _petal: PackedVector2Array = PackedVector2Array([
	Vector2(0, 2), Vector2(-5, -6), Vector2(-4, -12), Vector2(0, -18),
	Vector2(4, -12), Vector2(5, -6), Vector2(0, 2)
])

func _init() -> void:
	for key: String in VEINS.ROOMS:
		_rooms[key] = _make_room(key)
	for pair: Array in VEINS.LINKS:
		_trails.append(_make_trail(_rooms[pair[0]], _rooms[pair[1]], pair[2]))
	for count in range(_rooms.size() + 1):
		_counts.append("%d / %d" % [count, _rooms.size()])
	var gradient: Gradient = Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.38, 0.76, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.58), Color(1, 1, 1, 0.1), Color(1, 1, 1, 0)])
	_wash.width = 128
	_wash.height = 128
	_wash.fill = GradientTexture2D.FILL_RADIAL
	_wash.fill_from = Vector2(0.5, 0.5)
	_wash.fill_to = Vector2(1, 0.5)
	_wash.gradient = gradient
	_cloud = _cloud_stroke()
	_cartouche_edge = _cartouche.duplicate()
	_cartouche_edge.append(_cartouche[0])
	_cliff = _peak.duplicate()
	_cliff.append(Vector2(182, 172))
	_cliff.append(Vector2(-186, 172))
	for point: Vector2 in _cliff:
		_stone_ink.append(Color(Color("416373"), 0.68 * (1.0 - point.y / 172.0)))
	for row in range(10):
		var start: Vector2 = Vector2(24 + (row * 29) % 88, 420 + row * 13)
		for step in range(54):
			var end: Vector2 = Vector2(start.x + 21, 420 + row * 13 + 3.0 * sin(step * 0.7 + row))
			if (step + row * 3) % 11 < 8:
				_waves.append(start)
				_waves.append(end)
			start = end

func setup(theme: Theme) -> void:
	_font = theme.default_font if theme != null else null
	if _font == null:
		_font = ThemeDB.fallback_font
	_heading = _font
	if theme != null and theme.has_font(&"font", &"JourneyHeading"):
		_heading = theme.get_font(&"font", &"JourneyHeading")
	_close_size = 0
	_clue_sizes.clear()
	for key: String in SEED_CLUES:
		var size := 18
		while size > 15 and _font.get_string_size(SEED_CLUES[key], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > 476:
			size -= 1
		_clue_sizes[key] = size

func _make_room(key: String) -> ChartRoom:
	var data: Dictionary = VEINS.ROOMS[key]
	var layout: Dictionary = CHAMBERS.LAYOUT[key]
	var cell: Vector2i = data.cell
	var region: Array = REGIONS[data.art]
	var detail: Vector3 = OFFSETS_AND_RADII[key]
	var room: ChartRoom = ChartRoom.new()
	room.key = key
	room.title = data.name
	room.verse = layout.verse
	room.shrine = SHRINES.has(data.anchor)
	room.caption = String(region[0]) + String(region[1])
	if room.shrine:
		room.caption += "  ·  通往" + String(SHRINES[data.anchor])
	room.tint = region[2]
	room.pos = ORIGIN + Vector2(cell) * PITCH + Vector2(detail.x, detail.y)
	room.radius = detail.z
	room.phase = cell.x * 2.63 + cell.y * 4.17
	_contour(room, -1.0 if (cell.x + cell.y) % 2 != 0 else 1.0)
	var left: float = -room.radius * (0.31 if room.shrine else 0.69)
	var span: float = room.radius * 0.69 - left
	for ledge: Array in layout.land:
		var start: float = maxf(0.0, float(ledge[0]))
		var end: float = minf(1280.0, float(ledge[0]) + float(ledge[2]))
		var level: float = -28.0 + float(ledge[1]) * 0.037
		room.ledges.append(Vector2(left + start * span / 1280.0, level))
		room.ledges.append(Vector2(left + end * span / 1280.0, level))
	return room

func _contour(room: ChartRoom, sign_x: float) -> void:
	var outline: Array = CONTOUR
	var rounded: bool = false
	match room.key:
		"bridge", "arch", "bell", "brook", "lotus", "pool":
			outline = BANK
			rounded = true
		"summit", "falls", "coal", "wind", "fire":
			outline = SPIRE
	var corners: PackedVector2Array = PackedVector2Array()
	for mark: Vector2 in outline:
		var drift: float = sin(room.phase + mark.x * 6.1) * 4.0
		var grain: float = sin(room.phase * 1.7 + mark.x * 19.0 + mark.y) * 2.6
		var height: float = mark.y + (drift + grain) * (0.54 if rounded else 1.0)
		var point: Vector2 = Vector2(mark.x * room.radius * sign_x, height)
		corners.append(point)
		room.bounds = room.bounds.expand(point)
	room.bounds = room.bounds.grow(1.0)
	if rounded:
		for index in range(corners.size()):
			room.shape.append(corners[index].lerp(corners[index - 1], 0.29))
			room.shape.append(corners[index].lerp(corners[(index + 1) % corners.size()], 0.29))
	else:
		room.shape = corners
	room.ridge = room.shape.slice(1, 34 if rounded else 17)
	room.border = room.shape.duplicate()
	room.border.append(room.shape[0])

func _make_trail(first: ChartRoom, second: ChartRoom, need: String) -> Trail:
	var trail: Trail = Trail.new()
	trail.start = first.key
	trail.finish = second.key
	trail.need = need
	trail.id = VEINS.between(first.key, second.key)
	trail.phase = first.phase + second.phase * 0.47
	var direction: Vector2 = first.pos.direction_to(second.pos)
	var across: bool = absf(direction.x) > absf(direction.y)
	var start: Vector2 = first.pos + direction * (first.radius - 12.0 if across else 23.0)
	var end: Vector2 = second.pos - direction * (second.radius - 12.0 if across else 23.0)
	var bend: Vector2 = direction.orthogonal() * (13.0 if sin(trail.phase) > 0.0 else -13.0)
	var outwards: Vector2 = start.lerp(end, 0.3) + bend
	var inwards: Vector2 = start.lerp(end, 0.7) - bend * 0.64
	for step in range(17):
		trail.path.append(start.bezier_interpolate(outwards, inwards, end, step / 16.0))
	return trail

func center(key: String) -> Vector2:
	return _rooms[key].pos if _rooms.has(key) else Vector2.ZERO

func at(point: Vector2) -> String:
	for key: String in _rooms:
		var room: ChartRoom = _rooms[key]
		var local: Vector2 = point - room.pos
		if room.bounds.has_point(local) and Geometry2D.is_point_in_polygon(local, room.shape):
			return key
	return ""

func paint(c: CanvasItem, current: String, goal: String, seen: Array, seeds: Array, opened: Array, skills: Dictionary, focus: String, t: float) -> void:
	var selected: String = focus if _rooms.has(focus) else current
	var pulse: float = 0.5 + 0.5 * sin(t * 2.8)
	_landscape(c, t)
	_prepare_guidance(current, goal, seen, opened, skills)
	for trail: Trail in _trails:
		_passage(c, trail, seen, opened, skills, t)
	var visited: int = 0
	var collected: int = 0
	for key: String in _rooms:
		var known: bool = seen.has(key)
		var found: bool = seeds.has(key)
		visited += int(known)
		collected += int(found)
		_chamber(c, _rooms[key], known, found, key == current, key == goal, key == selected, t, pulse)
	_inscriptions(c, visited, collected)
	_legend(c)
	_details(c, selected, current, goal, seen, seeds, skills)

func _text(c: CanvasItem, point: Vector2, value: String, size: int, tint: Color, width: float, heading: bool = false) -> void:
	var face: Font = _heading if heading else _font
	var baseline: float = face.get_ascent(size) - 0.5 * face.get_height(size)
	var start: Vector2 = (point + Vector2(-width * 0.5, baseline)).round()
	c.draw_string(face, start, value, HORIZONTAL_ALIGNMENT_CENTER, width, size, tint)

func _light(c: CanvasItem, point: Vector2, radius: Vector2, tint: Color) -> void:
	c.draw_texture_rect(_wash, Rect2(point - radius, radius * 2.0), false, tint)

func _cloud_stroke() -> PackedVector2Array:
	var controls: PackedVector2Array = PackedVector2Array([
		Vector2(-102, 7),
		Vector2(-76, 6), Vector2(-65, 4), Vector2(-47, 3),
		Vector2(-55, -9), Vector2(-31, -16), Vector2(-24, -7),
		Vector2(-19, -28), Vector2(5, -29), Vector2(12, -16),
		Vector2(21, 1), Vector2(-7, 4), Vector2(1, -10),
		Vector2(2, -5), Vector2(9, -6), Vector2(7, -12),
		Vector2(4, -19), Vector2(-12, -16), Vector2(-12, -4),
		Vector2(-12, 13), Vector2(22, 9), Vector2(21, -8),
		Vector2(29, -17), Vector2(45, -13), Vector2(41, -3),
		Vector2(52, -5), Vector2(56, -2), Vector2(57, 2),
		Vector2(74, 3), Vector2(86, 4), Vector2(103, 6)
	])
	var stroke: PackedVector2Array = PackedVector2Array([controls[0]])
	for index in range(0, controls.size() - 1, 3):
		for step in range(1, 8):
			stroke.append(controls[index].bezier_interpolate(
				controls[index + 1], controls[index + 2], controls[index + 3], step / 7.0))
	return stroke

func _landscape(c: CanvasItem, t: float) -> void:
	c.draw_rect(PAGE, INK)
	_light(c, Vector2(617, 142), Vector2(870, 537), Color("204555"))
	_light(c, Vector2(416, 499), Vector2(740, 165), Color("25344e"))
	var moon: Vector2 = Vector2(367, 86)
	_light(c, moon, Vector2(161, 161), Color("b9ac8366"))
	c.draw_circle(moon, 42, Color("e4dcb8"), true, -1, true)
	c.draw_arc(moon, 51, -2.96, 1.06, 50, Color(GOLD, 0.66), 1.1, true)
	c.draw_arc(moon, 55, -1.97, -0.78, 18, Color(GOLD, 0.37), 1.0, true)
	for peak: Vector3 in PEAKS:
		c.draw_set_transform(Vector2(peak.x, peak.y), 0, Vector2(peak.z, absf(peak.z)))
		c.draw_polygon(_cliff, _stone_ink)
		c.draw_polyline(_peak, Color("9bbfc449"), 1.1, true)
		c.draw_multiline(_strokes, Color("afcfd533"), 1.2, true)
	c.draw_set_transform(Vector2.ZERO)
	for key: String in _rooms:
		var room: ChartRoom = _rooms[key]
		_light(c, room.pos, Vector2(room.radius * 2.36, 112), Color(room.tint, 0.24))
	c.draw_multiline(_waves, Color("95c6db29"), 1.0, true)
	for cloud: Vector3 in MISTS:
		var offset: float = sin(t * 0.17 + cloud.x) * 9.0
		var position: Vector2 = Vector2(cloud.x + offset, cloud.y)
		c.draw_set_transform(position, 0, Vector2(cloud.z, absf(cloud.z) * 0.88))
		c.draw_polyline(_cloud, Color("b9d5d54d"), 1.3, true)
		c.draw_line(Vector2(-65, 12), Vector2(39, 12), Color("dcd5ae45"), 1.2, true)
	c.draw_set_transform(Vector2.ZERO)
	for index in range(25):
		var phase: float = t * 0.53 + index * 2.31
		var pos: Vector2 = Vector2(63 + (index * 347) % 1154, 148 + (index * 67) % 381)
		pos += Vector2(8.0 * sin(phase), 5.0 * cos(phase))
		c.draw_circle(pos, 1.5, Color(GOLD, 0.42 + 0.31 * sin(phase)), true, -1, true)

func _passage(c: CanvasItem, trail: Trail, seen: Array, opened: Array, skills: Dictionary, t: float) -> void:
	var near: bool = seen.has(trail.start) or seen.has(trail.finish)
	var sealed: bool = trail.need == "axe" and not opened.has(trail.id)
	var locked: bool = not trail.need.is_empty() and not skills.get(trail.need, false)
	var clear: bool = not sealed and not locked
	var tint: Color = Color("526775") if near else Color("324755")
	if clear and near:
		tint = GOLD if seen.has(trail.start) and seen.has(trail.finish) else Color("c3a572")
	c.draw_polyline(trail.path, Color(INK, 0.85), 7.0, true)
	c.draw_polyline(trail.path, tint, 2.2 if near else 1.5, true)
	if sealed and not locked:
		_crack(c, trail.path[8], 0.65 + 0.25 * sin(t * 2.4 + trail.phase))
	elif locked and near:
		_seal(c, trail.path[8], SIGILS[trail.need])
	if _guidance.has(trail.id):
		var step: Dictionary = _guidance[trail.id]
		_paint_beacon(c, trail.path, step.start == trail.start, step.first, sealed, t)
	elif clear and near:
		var progress: float = 8.0 + 7.5 * sin(t * 1.16 + trail.phase)
		var index: int = floori(progress)
		var head: Vector2 = trail.path[index].lerp(trail.path[index + 1], progress - index)
		_light(c, head, Vector2(14, 14), Color(GOLD, 0.58))
		c.draw_circle(head, 2.3, Color("fff8d6"), true, -1, true)

func _chamber(c: CanvasItem, room: ChartRoom, known: bool, found: bool, here: bool, goal: bool, selected: bool, t: float, pulse: float) -> void:
	var visible: bool = known or here
	var named: bool = visible or goal or room.key == "summit"
	var rim: Color = room.tint if visible else Color("465c68")
	if goal:
		rim = GOLD
	elif here:
		rim = JADE
	var fill: Color = INK.lerp(room.tint, 0.17) if visible else Color("0b1c28")
	if selected:
		fill = fill.lerp(room.tint, 0.08)
	c.draw_set_transform(room.pos)
	c.draw_polyline(room.border, Color(INK, 0.78), 8.0, true)
	if selected:
		c.draw_polyline(room.border, Color(WHITE, 0.28 + 0.14 * pulse), 10.0, true)
	c.draw_colored_polygon(room.shape, fill)
	c.draw_polyline(room.border, rim, 2.6 if here or goal else 1.6, true)
	if visible:
		_light(c, Vector2(0, -11), Vector2(room.radius * 0.9, 31), Color(room.tint, 0.2))
		c.draw_polyline(room.ridge, rim.lerp(WHITE, 0.45), 1.8, true)
		c.draw_multiline(room.ledges, Color(room.tint, 0.74), 1.8, true)
		if room.shrine:
			_shrine(c, Vector2(-room.radius * 0.51, -12))
	else:
		var drift: float = sin(t * 0.48 + room.phase) * 7.0
		var mist: Vector2 = Vector2(drift, -13 if named else 0)
		_light(c, mist, Vector2(room.radius * 0.92, 32), Color(room.tint, 0.12))
		c.draw_set_transform(room.pos + mist, 0, Vector2(room.radius * 0.006, 0.54 + sin(room.phase) * 0.16))
		c.draw_polyline(_cloud, Color(room.tint, 0.29), 2.4, true)
		c.draw_set_transform(room.pos)
	if selected:
		c.draw_polyline(room.ridge, WHITE, 2.2, true)
		c.draw_line(Vector2(-16, 24), Vector2(16, 24), WHITE, 1.5, true)
	if named:
		var name_tint: Color = GOLD if goal else (JADE if here else WHITE)
		_text(c, Vector2(0, 10), room.title, 21, name_tint, 76, true)
	if found:
		_seed(c, Vector2(49, 10))
	if here:
		_here(c, Vector2(-49, 10), pulse)
	c.draw_set_transform(Vector2.ZERO)
	if goal:
		_destination(c, room.pos + Vector2(0, -14), pulse)

func _here(c: CanvasItem, point: Vector2, pulse: float) -> void:
	_light(c, point, Vector2(20, 20), Color(JADE, 0.48))
	c.draw_circle(point, 9.0 + pulse * 2.0, Color(JADE, 0.95 - pulse * 0.4), false, 1.7, true)
	c.draw_circle(point, 5.3, JADE, true, -1, true)
	c.draw_circle(point, 2.4, WHITE, true, -1, true)

func _destination(c: CanvasItem, point: Vector2, pulse: float) -> void:
	c.draw_circle(point, 11, INK, true, -1, true)
	_light(c, point, Vector2(23, 23), Color(GOLD, 0.33 + pulse * 0.27))
	c.draw_set_transform(point, 0, Vector2.ONE * (0.95 + pulse * 0.13))
	c.draw_colored_polygon(_star, GOLD)
	c.draw_circle(Vector2.ZERO, 2.6, WHITE, true, -1, true)
	c.draw_set_transform(Vector2.ZERO)

func _seed(c: CanvasItem, point: Vector2) -> void:
	c.draw_circle(point, 8.2, INK, true, -1, true)
	c.draw_circle(point, 8.2, LOTUS, false, 2.2, true)
	c.draw_circle(point, 2.9, GOLD, true, -1, true)

func _shrine(c: CanvasItem, point: Vector2) -> void:
	c.draw_line(point + Vector2(-10, -5), point + Vector2(10, -5), GOLD, 2.1, true)
	c.draw_line(point + Vector2(-7, -1), point + Vector2(7, -1), GOLD, 1.5, true)
	for side: int in SIDES:
		var foot: Vector2 = point + Vector2(side * 5, 7)
		c.draw_line(foot, foot + Vector2(0, -12), GOLD, 2, true)
		c.draw_line(point + Vector2(0, -9), point + Vector2(side * 9, -5), GOLD, 1.7, true)

func _seal(c: CanvasItem, point: Vector2, sigil: String) -> void:
	c.draw_circle(point, 13, INK, true, -1, true)
	c.draw_circle(point, 13, Color("7a939d"), false, 1.4, true)
	_text(c, point, sigil, 16, ASH, 24, true)

func _crack(c: CanvasItem, point: Vector2, strength: float) -> void:
	_light(c, point, Vector2(22, 22), Color(AMBER, strength))
	c.draw_set_transform(point)
	c.draw_circle(Vector2.ZERO, 11.8, Color("472d24"), true, -1, true)
	c.draw_polyline(_stone, AMBER, 1.8, true)
	c.draw_polyline(_split, Color("fff3b9"), 2.4, true)
	c.draw_set_transform(Vector2.ZERO)

func _inscriptions(c: CanvasItem, visited: int, collected: int) -> void:
	c.draw_rect(Rect2(0, 550, 1280, 170), Color("081721"))
	c.draw_rect(Rect2(13, 13, 1254, 694), RULE, false, 1.0)
	for side: int in SIDES:
		for vertical: int in SIDES:
			var corner: Vector2 = Vector2(640 + side * 622, 360 + vertical * 342)
			c.draw_line(corner, corner - Vector2(side * 24, 0), GOLD, 1.6, true)
			c.draw_line(corner, corner - Vector2(0, vertical * 24), GOLD, 1.6, true)
		c.draw_line(Vector2(640 + side * 25, 550), Vector2(640 + side * 614, 550), RULE)
	for leaf in range(-2, 3):
		c.draw_set_transform(Vector2(640, 552), leaf * 0.63)
		c.draw_polyline(_petal, GOLD, 1.4, true)
	for region: String in REGIONS:
		var label: Array = REGIONS[region]
		var tint: Color = label[2]
		c.draw_set_transform(label[3])
		c.draw_colored_polygon(_cartouche, INK.lerp(tint, 0.08))
		c.draw_polyline(_cartouche_edge, Color(tint, 0.72), 1.3, true)
		_text(c, Vector2(0, -10), label[0], 17, tint, 24, true)
		_text(c, Vector2(0, 10), label[1], 17, tint, 24, true)
	c.draw_set_transform(Vector2.ZERO)
	c.draw_rect(Rect2(49, 44, 32, 53), Color("a74431"))
	c.draw_rect(Rect2(52, 47, 26, 47), Color("f1cca2"), false, 1.0)
	_text(c, Vector2(65, 60), "华", 18, WHITE, 24, true)
	_text(c, Vector2(65, 81), "山", 18, WHITE, 24, true)
	_text(c, Vector2(195, 70), "莲 灯 古 道", 38, WHITE, 218, true)
	c.draw_line(Vector2(49, 108), Vector2(298, 108), RULE)
	_text(c, Vector2(77, 130), "已踏足", 18, ASH, 64)
	_text(c, Vector2(145, 130), _counts[visited], 20, WHITE, 75)
	c.draw_line(Vector2(188, 121), Vector2(188, 139), RULE)
	_text(c, Vector2(218, 130), "莲种", 18, LOTUS, 44)
	_text(c, Vector2(276, 130), _counts[collected], 20, GOLD, 76)
	c.draw_rect(Rect2(1159, 22, 97, 40), INK)
	c.draw_rect(Rect2(1159, 22, 97, 40), RULE, false, 1.3)
	c.draw_line(Vector2(1175, 36), Vector2(1187, 48), GOLD, 2.0, true)
	c.draw_line(Vector2(1187, 36), Vector2(1175, 48), GOLD, 2.0, true)
	_text(c, Vector2(1220, 42), "合卷", 19, WHITE, 52, true)

func _legend(c: CanvasItem) -> void:
	c.draw_line(Vector2(964, 412), Vector2(1236, 412), RULE)
	_here(c, Vector2(983, 438), 0.5)
	_destination(c, Vector2(1124, 438), 0.5)
	_seed(c, Vector2(983, 477))
	_shrine(c, Vector2(1124, 477))
	_seal(c, Vector2(983, 516), "弓")
	_crack(c, Vector2(1124, 516), 0.58)
	_text(c, Vector2(1041, 438), "所在位置", 17, WHITE, 86)
	_text(c, Vector2(1182, 438), "当前目标", 17, WHITE, 86)
	_text(c, Vector2(1041, 477), "已拾莲种", 17, WHITE, 86)
	_text(c, Vector2(1182, 477), "主线祭台", 17, WHITE, 86)
	_text(c, Vector2(1041, 516), "通行所需", 17, ASH, 86)
	_text(c, Vector2(1182, 516), "可劈封石", 17, AMBER, 86)

func _seed_hint(selected: String, current: String, seen: Array, seeds: Array) -> String:
	if selected in seeds or (selected != current and selected not in seen):
		return ""
	return SEED_CLUES.get(selected, "")

func _details(c: CanvasItem, selected: String, current: String, goal: String, seen: Array, seeds: Array, skills: Dictionary) -> void:
	c.draw_line(Vector2(338, 570), Vector2(338, 625), RULE)
	c.draw_line(Vector2(845, 570), Vector2(845, 625), RULE)
	if _rooms.has(selected):
		var room: ChartRoom = _rooms[selected]
		var known: bool = seen.has(selected) or selected == current
		var named: bool = known or selected == goal or selected == "summit"
		var title: String = room.title if named else "未见"
		var state: String = "可传送" if known else "未踏足"
		var accent: Color = WHITE if known else ASH
		if selected == current:
			state = "所在位置"
			accent = JADE
		elif selected == goal:
			state = "目标 · 可传送" if known else "目标 · 未见"
			accent = GOLD
		_text(c, Vector2(102, 581), title, 26, accent, 132, true)
		_text(c, Vector2(247, 582), state, 18, accent, 150)
		if known:
			var found: bool = seeds.has(selected)
			_text(c, Vector2(116, 617), room.caption, 17, room.tint, 186)
			_text(c, Vector2(262, 617), "莲种已拾" if found else "寻莲线索 →", 17, LOTUS if found else Color("ffd4e8"), 114)
			var clue := _seed_hint(selected, current, seen, seeds)
			var guided := selected == current and not _route_label.is_empty()
			if guided or not clue.is_empty():
				var heading := _route_label if guided else room.verse
				_text(c, Vector2(592, 582), heading, 20, GOLD if guided else WHITE, 478, true)
				if clue.is_empty():
					_text(c, Vector2(592, 617), room.verse, 17, WHITE, 478, true)
				else:
					_text(c, Vector2(592, 617), clue, _clue_sizes[selected], Color("ffd4e8"), 478)
			else:
				_text(c, Vector2(592, 597), room.verse, 20, WHITE, 478, true)
		else:
			_text(c, Vector2(180, 617), "云雾未散", 17, ASH, 268)
			_text(c, Vector2(592, 597), "踏足此地后，便可循灯传送。", 20, WHITE, 478, true)
	var column: int = 0
	for skill: String in SIGILS:
		var owned: bool = skills.get(skill, false)
		var pos: Vector2 = Vector2(919 + column * 127, 582)
		_text(c, pos, VEINS.GATE_TITLES[skill], 19, GOLD if owned else ASH, 118, true)
		c.draw_circle(pos + Vector2(-24, 34), 3.5, GOLD if owned else ASH, owned, -1.0 if owned else 1.2, true)
		_text(c, pos + Vector2(8, 34), "已得" if owned else "未得", 17, WHITE if owned else ASH, 62)
		column += 1
	_controls(c)

func _controls(c: CanvasItem) -> void:
	if _last_key != close_key or _close_size == 0:
		_last_key = close_key
		_close_text = "Back  或  Esc / B"
		if not close_key.is_empty() and close_key != "Back" and close_key != "未设置":
			_close_text = close_key + " / " + _close_text
		_close_size = 18
		while _close_size > 14 and _font.get_string_size(_close_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _close_size).x > 310:
			_close_size -= 1
	c.draw_line(Vector2(37, 645), Vector2(1243, 645), RULE)
	c.draw_line(Vector2(285, 665), Vector2(285, 687), RULE)
	c.draw_line(Vector2(829, 665), Vector2(829, 687), RULE)
	_text(c, Vector2(124, 675), "方向键 / 摇杆", 18, GOLD, 155)
	_text(c, Vector2(228, 675), "选点", 18, WHITE, 58)
	_text(c, Vector2(449, 675), "回车 / A  或  鼠标点击", 18, GOLD, 268)
	_text(c, Vector2(676, 675), "传送至已踏足地点", 18, WHITE, 206)
	_text(c, Vector2(1006, 675), _close_text, _close_size, GOLD, 310)
	_text(c, Vector2(1197, 675), "关闭", 18, WHITE, 60)

# 08: cache a short, spoiler-free prefix of the real route. Visiting/opening
# rooms mutates arrays in place, so retain value snapshots rather than aliases.
func _prepare_guidance(current: String, goal: String, seen: Array, opened: Array, skills: Dictionary) -> void:
	var bits: int = int(bool(skills.get("bow",false))) + 2 * int(bool(skills.get("axe",false))) + 4 * int(bool(skills.get("soul",false)))
	if not _route_cache.is_empty() and _route_cache[0] == current and _route_cache[1] == goal and _route_cache[2] == bits and _route_cache[3] == seen and _route_cache[4] == opened:
		return
	_route_cache = [current, goal, bits, seen.duplicate(), opened.duplicate()]
	_guidance.clear()
	_route_label = ""
	if not VEINS.ROOMS.has(current) or not VEINS.ROOMS.has(goal):
		return
	if current == goal:
		_route_label = "已到目标  ·  在灯龛前离开古道"
		return
	var origin: String = current
	var visited: Dictionary = {}
	while origin != goal and not visited.has(origin):
		visited[origin] = true
		var next: String = VEINS.next_hop(origin, goal, skills)
		if next.is_empty() or visited.has(next):
			break
		var dir: Vector2i = VEINS.ROOMS[next].cell - VEINS.ROOMS[origin].cell
		var edge: Dictionary = VEINS.ends(origin).get(dir, {})
		if edge.is_empty() or edge.key != next or (edge.need != "" and not skills.get(edge.need, false)):
			break
		var stone: bool = edge.need == "axe" and not opened.has(edge.id)
		var first: bool = origin == current
		_guidance[edge.id] = {"start":origin,"first":first,"stone":stone}
		if first:
			var toward: String = {Vector2i.LEFT:"往左", Vector2i.RIGHT:"往右", Vector2i.UP:"向上", Vector2i.DOWN:"向下"}.get(dir, "")
			var label: String = VEINS.ROOMS[next].name if next in seen or next == goal else "未探之地"
			_route_label = "循金羽  ·  %s%s  ·  %s" % [toward, "劈开封石" if stone else "走", label]
		if stone or not next in seen:
			break
		origin = next

static func _beacon_u(lo: float, hi: float, progress: float, forward: bool) -> float:
	var u: float = lerpf(lo, hi, progress)
	return u if forward else 1.0 - u

func _paint_beacon(c: CanvasItem, path: PackedVector2Array, forward: bool, first: bool, sealed: bool, t: float) -> void:
	if path.size() < 2:
		return
	var total: float = 0.0
	for i: int in range(path.size() - 1):
		total += path[i].distance_to(path[i + 1])
	var u0: float = minf(14.0, total * 0.12) / maxf(total, 1.0)
	var u1: float = 0.5 - 21.0 / maxf(total, 1.0) if sealed else 1.0 - u0
	var span: float = (u1 - u0) * total
	if span < 9.0:
		if sealed:
			var mid := _beacon_at(path, 0.5)
			c.draw_arc(mid,16,0.0,TAU,32,Color("fff5a2"),2.3,true)
		return
	var dim: float = 1.0 if first else 0.81
	var gold: Color = GOLD if first else GOLD.lerp(Color(0.66, 0.63, 0.55), 0.35)
	var ink: Color = Color(INK, 0.6 + 0.3 * dim)
	var flies: PackedFloat32Array = PackedFloat32Array()
	for k: int in range(2 if first else 1):
		flies.append(fposmod(t * 36.0 / span + float(k) * 0.5, 1.0))
	var marks: int = maxi(1, int(span / 35.0))
	for k: int in range(marks):
		var s: float = (float(k) + 0.5) / float(marks)
		var glow: float = 0.0
		for f: float in flies:
			glow = maxf(glow, 1.0 - absf(f - s) * span / 18.0)
		var u: float = _beacon_u(u0, u1, s, forward)
		var tint: Color = Color(gold.lerp(Color.WHITE, 0.3 * glow), dim * (0.6 + 0.3 * s + 0.1 * glow))
		_beacon_feather(c, _beacon_at(path, u), _beacon_dir(path, u, forward), tint, ink)
	for f: float in flies:
		var u: float = _beacon_u(u0, u1, f, forward)
		var p: Vector2 = _beacon_at(path, u)
		var d: Vector2 = _beacon_dir(path, u, forward)
		var a: float = sin(PI * f) * dim
		var tint: Color = JADE.lerp(GOLD, smoothstep(0.0, 0.6, f))
		for j: int in range(1, 4):
			c.draw_circle(p - d * 3.5 * float(j), 1.8 - 0.4 * float(j), Color(tint, a * (0.6 - 0.15 * float(j))))
		_light(c, p, Vector2.ONE * (7.0 if sealed else (12.0 if first else 8.0)), Color(tint, a))
		c.draw_circle(p, 2.1 if first else 1.6, Color(PEARL_GLOW, a), true, -1, true)

func _beacon_at(path: PackedVector2Array, u: float) -> Vector2:
	var f: float = clampf(u, 0.0, 1.0) * float(path.size() - 1)
	var i: int = mini(int(f), path.size() - 2)
	return path[i].lerp(path[i + 1], f - float(i))

func _beacon_dir(path: PackedVector2Array, u: float, forward: bool) -> Vector2:
	var d: Vector2 = (_beacon_at(path, u + 0.03) - _beacon_at(path, u - 0.03)).normalized()
	return d if forward else -d

func _beacon_feather(c: CanvasItem, p: Vector2, d: Vector2, gold: Color, ink: Color) -> void:
	var n: Vector2 = d.orthogonal()
	_light(c, p, Vector2(15, 15), Color("edbb5c80"))
	c.draw_circle(p, 8.8, Color(INK, 0.96), true, -1, true)
	c.draw_polyline(PackedVector2Array([p - d*3.8 - n*5.4, p+d*3.4, p-d*3.8+n*5.4]), Color("fff2b3"), 3.0, true)
	_beacon_petal(c, p + d * 1.5, p - d * 3.5 + n * 4.5, 1.6, gold, Color(ink, 0.23))
	_beacon_petal(c, p + d * 1.5, p - d * 3.5 - n * 4.5, 1.6, gold, Color(ink, 0.23))
	_beacon_petal(c, p - d * 4.5, p + d * 5.0, 2.0, gold, Color(ink, 0.23))

func _beacon_petal(c: CanvasItem, a: Vector2, b: Vector2, w: float, fill: Color, ink: Color) -> void:
	var m: Vector2 = a.lerp(b, 0.4)
	var n: Vector2 = (b - a).orthogonal().normalized() * w
	c.draw_colored_polygon(PackedVector2Array([a, m + n, b, m - n]), fill)
	c.draw_polyline(PackedVector2Array([a, m + n, b, m - n, a]), ink, 0.9, true)
