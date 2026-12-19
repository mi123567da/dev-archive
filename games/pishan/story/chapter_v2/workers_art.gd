extends RefCounted

const HENG: int = 0
const LIANG: int = 1
const WORKER: int = 2
const NAMES: Array[String] = ["公冶衡", "阿梁", "工人"]
const BUILD: Array[Vector2] = [Vector2(1.10, 1.04), Vector2(0.96, 1.01), Vector2(1.13, 0.96)]
const BOW: Array[float] = [0.15, 0.21, 0.31]
const REST: Array[float] = [0.035, -0.045, 0.12]
const NEAR_BOUND: Array[Vector2] = [Vector2(-0.21, 1.50), Vector2(0.35, 2.18), Vector2(0.26, 0.76)]
const FAR_BOUND: Array[Vector2] = [Vector2(0.49, 0.14), Vector2(0.67, 0.08), Vector2(0.46, 0.04)]
const NEAR_FREE: Array[Vector2] = [Vector2(-0.14, 0.98), Vector2(0.91, 1.98), Vector2(1.34, 3.09)]
const FAR_FREE: Array[Vector2] = [Vector2(0.31, 0.16), Vector2(-0.32, 0.48), Vector2(0.44, 0.22)]
const INK: Color = Color("14232d")
const HAIR: Color = Color("19232a")
const MOON: Color = Color("e5eadd")
const BRASS: Color = Color("efbf75")
const FIRE: Color = Color("ffe1a0")
const FAR_TINT: Color = Color("96a7b4")
const DARK: Array[Color] = [Color("433435"), Color("183b42"), Color("29374a")]
const CLOTH: Array[Color] = [Color("966342"), Color("36746f"), Color("456178")]
const LIGHT: Array[Color] = [Color("d9a465"), Color("88b9a1"), Color("8ca9b3")]
const SKIN: Array[Color] = [Color("bb7550"), Color("d79165"), Color("aa674a")]


class Wash:
	var vertices: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	func fill(shade: Color, coords: Array, light: Color = Color.TRANSPARENT) -> void:
		var contour: PackedVector2Array = PackedVector2Array()
		var low: float = INF
		var high: float = -INF
		for offset: int in range(0, coords.size(), 2):
			var point: Vector2 = Vector2(float(coords[offset]), float(coords[offset + 1]))
			contour.append(point)
			var level: float = point.x - point.y * 0.55
			low = minf(low, level)
			high = maxf(high, level)
		var base: int = vertices.size()
		for corner: int in Geometry2D.triangulate_polygon(contour):
			indices.append(base + corner)
		for point: Vector2 in contour:
			vertices.append(point)
			var weight: float = (point.x - point.y * 0.55 - low) / maxf(high - low, 0.001)
			colors.append(shade.lerp(light, weight) if light.a > 0.0 else shade)

	func bake() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


var _coats: Array[ArrayMesh] = []
var _heads: Array[ArrayMesh] = []
var _sleeves: Array[ArrayMesh] = []
var _wrists: Array[ArrayMesh] = []
var _hands: Array[ArrayMesh] = []
var _trousers: Array[ArrayMesh] = []
var _gaiter: ArrayMesh
var _shoe: ArrayMesh
var _hammer: ArrayMesh
var _shadow: ArrayMesh
var _front_light: ArrayMesh
var _back_light: ArrayMesh
var _font: Font = ThemeDB.fallback_font


func _init() -> void:
	for index: int in NAMES.size():
		_coats.append(_coat(index))
		_heads.append(_portrait(index))
		_sleeves.append(_sleeve(index))
		_wrists.append(_forearm(index))
		_hands.append(_hand(index))
		_trousers.append(_trouser(index))
	_gaiter = _bindings()
	_shoe = _slipper()
	_hammer = _smith_tool()
	_shadow = _foot_shadow()
	_front_light = _rim(true)
	_back_light = _rim(false)


func paint(c: Node2D, t: float) -> void:
	var freed: bool = c.STATE.STAGES.find(c.state.stage) >= 2
	var elapsed: float = c.evacuation.elapsed if freed else 0.0
	var duration: float = c.evacuation.WALK_TIME
	var delay: float = c.evacuation.STAGGER
	var fade: float = 1.0 - smoothstep(0.0, duration * 0.075, elapsed)
	for index: int in NAMES.size():
		var foot: Vector2 = c.evacuation.foot_position(index, freed)
		var start: Vector2 = c.evacuation.CAPTIVE[index]
		var target: Vector2 = c.evacuation.SAFE[index]
		var phase: float = clampf((elapsed - delay * index) / duration, 0.0, 1.0)
		var facing: float = -1.0 if target.x < start.x else 1.0
		var ground: Vector2 = Vector2(foot.x, start.y)
		var stride: float = clampf(absf(target.x - start.x) * 0.056, 11.0, 19.0)
		c.draw_mesh(_shadow, null, Transform2D(0.0, ground))
		_figure(c, index, foot, ground.y, facing, phase, stride, t)
		var opacity: float = maxf(fade, smoothstep(0.88, 1.0, phase))
		if opacity > 0.0:
			_name(c, index, ground.round(), opacity)


func _figure(c: Node2D, index: int, foot: Vector2, floor_y: float, facing: float,
		phase: float, stride: float, t: float) -> void:
	var scale: Vector2 = BUILD[index]
	var root: Transform2D = Transform2D(Vector2(facing * scale.x, 0), Vector2(0, scale.y), foot)
	var breath: float = sin(t * (1.84 + index * 0.21) + index * 2.3)
	var released: float = smoothstep(0.17, 0.80, phase)
	var travel: float = smoothstep(0.0, 0.17, phase) * (1.0 - smoothstep(0.80, 1.0, phase))
	var beat: float = phase * PI * 5.0
	var swing: float = cos(beat)
	var stance: float = (7.0 + index) * (1.0 - 2.0 * released)
	var reach: float = lerpf(stance, stride * swing, travel)
	var step_lift: float = sin(beat) * travel
	var rise: float = (floor_y - foot.y) / scale.y
	var crouch: float = lerpf((1.0 - released) * 1.8 + rise, 3.2, travel)
	var hip: Vector2 = Vector2(0, -46.2 + crouch)
	var lean: float = lerpf(lerpf(BOW[index], REST[index], released), 0.22, travel)
	lean += 0.012 * breath + 0.022 * travel * swing
	var body: Transform2D = root * Transform2D(lean, hip)
	body.y *= 1.0 + breath * 0.012
	var fire_x: float = c.HEARTH.SOURCE.x - foot.x
	var glow: float = 0.28 + 0.65 * (1.0 - smoothstep(20.0, 280.0, absf(fire_x)))
	glow *= (0.94 + 0.06 * sin(7.1 * t + index)) * c.HEARTH.intensity(c.state.stage)
	var front: float = smoothstep(-40.0, 40.0, fire_x * facing)
	_leg(c, index, root, hip, -1.0, reach, step_lift, rise)
	_leg(c, index, root, hip, 1.0, reach, step_lift, rise)
	_arm(c, index, body, false, released, travel, swing, breath)
	c.draw_mesh(_coats[index], null, body)
	c.draw_mesh(_back_light, null, body, Color(FIRE, glow * (1.0 - front)))
	c.draw_mesh(_front_light, null, body, Color(FIRE, glow * front))
	var nod: float = lerpf(0.16, -0.06, released) - lean * 0.35 + breath * 0.023
	nod += travel * 0.04 * sin(beat * 2.0)
	var head: Transform2D = body * Transform2D(nod, Vector2(2, -29))
	c.draw_mesh(_heads[index], null, head)
	_arm(c, index, body, true, released, travel, swing, breath)


func _leg(c: Node2D, index: int, root: Transform2D, hip: Vector2, side: float,
		reach: float, step_lift: float, rise: float) -> void:
	var tint: Color = FAR_TINT if side < 0.0 else Color.WHITE
	var socket: Vector2 = hip + Vector2(0.14 * side * reach, 0)
	var lift: float = maxf(0.0, -side * step_lift)
	var ankle: Vector2 = Vector2(side * reach - lift * 6.0, rise - 4.0 - lift * 11.0)
	var axis: Vector2 = ankle - socket
	var bend: float = sqrt(maxf(0.0, 484.0 - axis.length_squared() * 0.25))
	var knee: Vector2 = socket.lerp(ankle, 0.5) + axis.orthogonal().normalized() * bend
	c.draw_mesh(_trousers[index], null, root * _bone(socket, knee), tint)
	c.draw_mesh(_gaiter, null, root * _bone(knee, ankle), tint)
	c.draw_mesh(_shoe, null, root * Transform2D(lift * 0.53, ankle), tint)


func _bone(start: Vector2, end: Vector2) -> Transform2D:
	var axis: Vector2 = end - start
	return Transform2D(axis.orthogonal().normalized(), axis / 22.0, start)


func _arm(c: Node2D, index: int, body: Transform2D, near: bool, released: float,
		travel: float, swing: float, breath: float) -> void:
	var pose: Vector2 = NEAR_BOUND[index] if near else FAR_BOUND[index]
	pose = pose.lerp(NEAR_FREE[index] if near else FAR_FREE[index], released)
	var counter: float = swing * (-1.0 if near else 1.0)
	pose = pose.lerp(Vector2(0.06 + counter * 0.73, 1.05 + counter * 0.70), travel)
	pose.y += breath * 0.035
	var tint: Color = Color.WHITE if near else FAR_TINT
	var shoulder: Vector2 = Vector2(-4 if near else 4, -23)
	var upper: Transform2D = body * Transform2D(-pose.x, shoulder)
	var elbow: Vector2 = shoulder + Vector2.DOWN.rotated(-pose.x) * 14.0
	var lower: Transform2D = body * Transform2D(-pose.y, elbow)
	var wrist: Transform2D = lower.translated_local(Vector2(0, 12))
	c.draw_mesh(_sleeves[index], null, upper, tint)
	c.draw_mesh(_wrists[index], null, lower, tint)
	if near and index == HENG:
		var grip: Vector2 = elbow + Vector2.DOWN.rotated(-pose.y) * 14.6
		c.draw_mesh(_hammer, null, body * Transform2D(-0.52 + counter * travel * 0.31, grip))
	c.draw_mesh(_hands[index], null, wrist, tint)


func _name(c: Node2D, index: int, foot: Vector2, opacity: float) -> void:
	var width: float = 60.0 if index == HENG else 44.0
	var corner: Vector2 = foot - Vector2(width * 0.5, 132)
	c.draw_rect(Rect2(corner, Vector2(width, 22)), Color(INK, opacity * 0.84))
	c.draw_rect(Rect2(corner + Vector2(2, 21), Vector2(width - 4, 1)), Color(BRASS, opacity * 0.58))
	c.draw_string(_font, corner + Vector2(0, 16), NAMES[index], HORIZONTAL_ALIGNMENT_CENTER,
		width, 16, Color(FIRE if index == HENG else MOON, opacity))


func _foot_shadow() -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(Color("101c2533"), [-26, 0, -16, -2, 8, -3, 23, -1, 27, 1, 15, 3, -13, 3])
	art.fill(Color("0e192554"), [-20, 0, -9, -2, 14, -1.8, 21, 0.6, 11, 2, -13, 1.7])
	art.fill(Color("0a141f77"), [-14, 0, 6, -1, 17, 0, 9, 1.2, -9, 1])
	return art.bake()


func _trouser(index: int) -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(INK, [-6, -4, 5, -4, 6, 5, 4.7, 13, 5.2, 18, 3.7, 23.5, -3, 24, -5.3, 19, -4.3, 14, -6.7, 8])
	art.fill(DARK[index], [-5, 0, 4, -1, 5, 6, 4, 13, 4.5, 18, 2.5, 22, -2, 22, -4, 17, -3, 14], Color("657077"))
	art.fill(Color("273947"), [-4, 6, 2, 11, -1.6, 11, 1.7, 18, -3, 14])
	art.fill(Color("abb6a7"), [3.8, 11, 3.8, 15, 4.6, 18, 0.8, 20, 3.2, 17])
	art.fill(INK, [-4.7, 17, 2.5, 20.4, -3.5, 19.6])
	return art.bake()


func _bindings() -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(INK, [-4.6, -1.6, 4, -2.3, 4.5, 3.2, 3, 9, 2.4, 21, -3, 22, -3.5, 13, -4.9, 6])
	art.fill(Color("405158"), [-3.5, 1, 3.6, 0, 2.1, 10, 1.7, 21, -2, 20, -3.6, 8], Color("a3ac9e"))
	art.fill(Color("283941"), [-4.3, 1.8, 3.9, 4.6, 3.5, 6.2, -4.4, 3.4])
	art.fill(Color("687a76"), [-4.6, 0, 3.8, -1.1, 4.1, 1.2, -4.3, 2.4], MOON)
	art.fill(Color("929e8e"), [-4.1, 6.7, 3.7, 2.4, 3.4, 4.5, -3.8, 8.3], MOON)
	art.fill(Color("bec4ac"), [-3.9, 6, 2.8, 10.1, 2.7, 11.6, -3.5, 8.1])
	art.fill(Color("687970"), [-3.4, 12, 3, 8, 2.7, 9.9, -3.1, 13.9], MOON)
	art.fill(Color("bac0aa"), [-3.2, 12, 2.4, 15.8, 2.3, 17.1, -3, 14.2])
	art.fill(Color("70817c"), [-2.9, 17.5, 2.6, 14.5, 2.3, 16.5, -2.8, 19.6], MOON)
	art.fill(Color("28363b"), [-3.4, 19, 3, 18, 3, 21, -3.4, 21.5])
	return art.bake()


func _slipper() -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(INK, [-3.5, -2.5, 2, -2, 4, -0.2, 8.7, 0.6, 9.8, 2.3, 9.2, 3.8, -3.8, 4, -4, 1])
	art.fill(Color("273843"), [-3, -1, 1, -1.6, 3, 0.4, 7.8, 1, 8.6, 2.3, -3.3, 2.4], Color("526368"))
	art.fill(Color("869088"), [-3.7, 2.6, 6.5, 2.6, 9.3, 2, 8.9, 3.4, -3.6, 3.7], MOON)
	art.fill(Color("cbb689"), [0.7, -1.8, 2, -2, 4.5, 1.3, 3, 1.2])
	art.fill(INK, [-3, 0, 0.8, 2, -3.2, 1.5])
	return art.bake()


func _sleeve(index: int) -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(INK, [-5, -1.3, -3, -4.3, 0, -5.2, 4, -3, 5.3, 1, 4.4, 8, 6, 12.8, -3.8, 15.4, -6, 9])
	art.fill(DARK[index], [-4.2, -1, -1.2, -4.3, 2.4, -3.2, 4.6, 0.4, 3.3, 7.6, 5.4, 12, -3.2, 14, -5.1, 8], LIGHT[index])
	art.fill(CLOTH[index], [-4.1, -0.8, -1.5, -3.5, 3, -2, 4.2, 2.4, 1.8, 6.8, -1, 2.5, -3.8, 6], LIGHT[index])
	art.fill(DARK[index], [-5, 4, -2.3, 7, 2.8, 9.4, -2.3, 8.5, -4.4, 10])
	art.fill(LIGHT[index], [-3.8, 9.7, 2.3, 8, 4.8, 6.4, 3.3, 9])
	if index == HENG:
		art.fill(Color("593b30"), [-5.2, 9.8, 4.2, 8.3, 5.7, 13, -4.1, 15.2], Color("ad7450"))
		art.fill(BRASS, [-5, 10.5, 4.4, 8.7, 4.6, 9.7, -4.8, 11.3])
	else:
		art.fill(Color("7d928f"), [-5, 10, 4.3, 8.4, 5.8, 12.4, 2.5, 14.2, -3.8, 14.7], MOON)
		art.fill(Color("465d65"), [-4.5, 12, 3.5, 10, 1, 11.3, -4, 13])
		art.fill(MOON, [1, 13.2, 5, 11, 5.3, 12.4, 2.2, 13.8])
	return art.bake()


func _forearm(index: int) -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(Color("382d2c"), [-3.5, -1, 2.9, -1, 3.4, 4, 2.1, 12.7, -2.1, 12.5, -3.7, 4.5])
	art.fill(SKIN[index], [-3, -0.5, 2.1, -0.6, 2.7, 4, 1.7, 12, -1.6, 12, -2.8, 4], Color("efb27e"))
	art.fill(Color("97553b"), [-3, 0, -0.6, 3, -1.1, 9, -2.7, 5])
	if index == HENG:
		art.fill(Color("392c2a"), [-3.3, 3, 3.7, 4, 2.4, 11.3, -2.6, 11], Color("895036"))
		art.fill(Color("ba8654"), [-3, 4.5, 3.3, 5.4, 3.2, 6.4, -2.8, 5.4])
		art.fill(BRASS, [1, 7.5, 2.3, 7.8, 2, 9, 0.8, 8.6])
	else:
		art.fill(Color("637575"), [-2.7, 8.7, 2.9, 7.8, 2.3, 11.8, -2.5, 11.9], MOON)
		art.fill(Color("485353"), [-2.4, 9.3, 2.4, 10.7, 2.2, 11.5, -2.3, 10.1])
	return art.bake()


func _hand(index: int) -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(Color("593a32"), [-2, -0.6, 1.9, -0.6, 3, 1.2, 2.6, 4.4, 0.4, 5.7, -2.5, 4.8, -2.9, 2.4])
	art.fill(SKIN[index], [-1.7, -0.5, 1.1, -0.5, 2.4, 1.4, 1.9, 4.2, -0.2, 5, -2, 4, -2.2, 1.7], Color("ffd095"))
	art.fill(Color("864632"), [-0.3, 1.4, 2.5, 2.1, 2.1, 3.2, 1.5, 2.4])
	art.fill(Color("ffca8a"), [0.5, 0.2, 2.2, 0.8, 3, 2.4, 1.9, 2, 0.5, 1.5])
	art.fill(Color("8a4e39"), [-2.2, 3, -0.2, 3.8, -2, 3.7])
	if index == LIANG:
		art.fill(Color("f0ae76"), [0.5, 3, 2.1, 2.4, 2.7, 7.3, 1.5, 7.1])
	elif index == WORKER:
		art.fill(SKIN[index], [-2, 3, 1.4, 2.9, 2.1, 6.2, 0.4, 7, -1.4, 6], Color("f5bb83"))
		art.fill(Color("764034"), [-0.9, 4.1, 0, 6.5, -0.7, 6])
	return art.bake()


func _smith_tool() -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(Color("362d2b"), [-1.6, -6, 1.5, -6, 1.3, 15, -1.7, 15.5])
	art.fill(Color("935530"), [-1, -5.4, 0.9, -5.4, 0.7, 14.5, -0.8, 14.7], BRASS)
	art.fill(Color("f3c57b"), [-1.5, -5.4, 1.6, -5.4, 1.6, -4, -1.4, -4.4])
	art.fill(INK, [-6.6, 11, -1, 9.6, 3.6, 10, 6.9, 9.5, 7.8, 11.3, 7.6, 16, 4, 16, -1, 15.2, -6.6, 14])
	art.fill(Color("465963"), [-6, 11.8, -1, 10.4, 3, 10.8, 6.5, 10, 6.9, 14.5, 1, 14.2, -6, 13.6], Color("94a6a4"))
	art.fill(MOON, [-5.9, 11.6, -0.5, 10, 4, 10.6, -0.4, 11.1])
	art.fill(Color("273539"), [4.9, 10.5, 6.8, 10.3, 7.1, 15.3, 5.3, 15])
	art.fill(BRASS, [6.1, 10.1, 7.2, 10, 7.5, 14.4, 6.6, 13.5])
	return art.bake()


func _coat(index: int) -> ArrayMesh:
	var art: Wash = Wash.new()
	art.fill(INK, [-9.7, -22, -6.2, -26, 0, -28.6, 6, -27, 9.6, -23, 11, -17,
		8.9, -7.5, 12, 5, 5.2, 7.7, 0.6, 5, -6.5, 8.4, -12.3, 7, -9, -4, -10.5, -14])
	art.fill(DARK[index], [-9, -21.5, -5.7, -25.3, 1, -28, 7.2, -25, 10, -18,
		7.8, -7, 11, 4.6, 5.7, 6.5, 0, 3.5, -6, 7.3, -11, 6.3, -8, -4], CLOTH[index])
	art.fill(CLOTH[index], [-6, -22, 2, -26, 8.1, -23, 9.6, -17, 7, -9.5, 2.5, -13, -3, -11], LIGHT[index])
	art.fill(DARK[index], [-8, -18, -1, -12.8, 7.5, -14.2, 0.3, -10.7, 5.3, -8, -7, -10])
	art.fill(LIGHT[index], [0, -10.3, 8.1, -13.2, 7.3, -11.6])
	art.fill(CLOTH[index], [-6, -4.7, 1, -4, -3, 5, -9.5, 6.1], LIGHT[index])
	art.fill(LIGHT[index], [3, -3.5, 7, -4.2, 10, 3.8, 5, 5.4])
	art.fill(DARK[index], [6, -3.1, 9, 4.6, 8, 5.1])
	art.fill(Color("613f34"), [-2.8, -33, 4.6, -33.7, 6, -26.2, 3.8, -22, -2.8, -26], SKIN[index])
	art.fill(INK, [4.8, -27.3, 7.8, -25, 2.1, -17, 0.6, -19])
	art.fill(MOON, [5.4, -26.9, 7.1, -25.5, 2.4, -18.5, 1.5, -20.8])
	art.fill(INK, [-6, -25.2, -2.5, -28.5, 7.6, -17.3, 6.9, -14.3])
	art.fill(Color("8daba5"), [-5.4, -25.8, -2.7, -28, 7.2, -17.2, 6.4, -15.8], MOON)
	art.fill(MOON, [-3.1, -27.6, -2.4, -28, 6.6, -18])
	if index == HENG:
		_apron(art)
	elif index == LIANG:
		art.fill(Color("315952"), [-7.7, -25, -3, -28.4, 1, -24.3, 7.5, -22.9, 6, -20, -1.4, -21], Color("81bda3"))
		art.fill(Color("b3d7ba"), [-5.7, -26.5, 0.8, -23.8, 6.6, -22.8, 2, -22.4])
		art.fill(Color("18313a"), [-9.2, 4.5, -0.6, -2, -3.6, 6, -5.6, 6.5])
		art.fill(Color("a0c6ad"), [-10.6, 5.2, -5.6, 5.8, 1.4, 1.6, -5, 6.9, -10.9, 6.3])
	else:
		art.fill(Color("6b4934"), [-7.6, -25, -4.7, -26, 8.4, -8.4, 6, -6.6], Color("cfa475"))
		art.fill(Color("e0b778"), [0, -15.6, 0.9, -16.4, 6.7, -9])
		art.fill(Color("253244"), [-9.3, 5.7, 0.6, 1, -1, 3.8, -6.2, 6.3])
	_belt(art, index)
	return art.bake()


func _apron(art: Wash) -> void:
	art.fill(Color("37282a"), [-3, -25.6, -0.9, -25.6, 2.8, -18.6, 7.9, -19, 8.7, -7,
		11.1, 9.6, 6.6, 13.2, 5.2, 8.5, 4.2, 13.9, -6.2, 13.1, -4.8, 3.4, -3, -5.2, 0, -18])
	art.fill(Color("502f29"), [1, -17.6, 7.8, -18.4, 7.1, -7, 10.1, 9.4, 7.2, 11.3,
		5.2, 6.5, 3.4, 12.7, -5.2, 12, -2, -4], Color("ab6642"))
	art.fill(Color("ae7348"), [-1.7, -5.5, 6.7, -6.3, 2, 2.2, -3.4, 6.3])
	art.fill(Color("74412f"), [2, 0, 5, 3.5, 6, 8, 3.5, 5])
	art.fill(Color("c88e58"), [-4.2, 9.5, 3.8, 10.5, 3.5, 11.4, -4.6, 10.6])
	art.fill(BRASS, [1, -17.6, 2.6, -17.6, 2.8, -16.1, 1.4, -16])
	art.fill(BRASS, [6.3, -18, 7.6, -18, 7.6, -16.4, 6.1, -16.6])


func _belt(art: Wash, index: int) -> void:
	art.fill(Color("2b2528"), [-9.4, -8.6, 3.8, -8.4, 9, -9.6, 9.4, -4.2, 3.2, -3.4, -9.5, -4])
	art.fill(Color("624238"), [-9.2, -7.7, 2.5, -7.3, 8.9, -8.7, 8.7, -5.4, 3, -4.5, -9.4, -5], Color("a06b48"))
	art.fill(BRASS, [4.6, -8.7, 8.2, -9.2, 8.8, -5, 5.1, -4.3])
	art.fill(DARK[index], [5.5, -7.7, 7.2, -8.1, 7.8, -5.9, 5.9, -5.5])
	if index == HENG:
		art.fill(INK, [-10.4, -6.4, -6, -6.1, -6.2, 4.4, -10.6, 4.9, -12.3, 2.1])
		art.fill(Color("874e33"), [-10.1, -4.9, -6.5, -5, -7.1, 3.7, -10, 3, -11.1, 1], BRASS)
		art.fill(Color("473433"), [-11, -4.2, -6.4, -4, -7, -2, -10, -1.4])
		art.fill(BRASS, [-9.6, -3.1, -8.2, -3.1, -8.1, -1.6, -9.6, -1.5])
	elif index == LIANG:
		art.fill(Color("49352d"), [-10, -6, -7.4, -5.6, -11.9, 6.9, -14, 11.2, -15.8, 9.5], Color("c56742"))
		art.fill(BRASS, [-9.8, -4.4, -8.4, -3.7, -11.1, 0.6, -12, -0.1])
		art.fill(INK, [-11, -3.5, -6.7, -3.9, -4.6, -0.7, -5, 4.8, -8.8, 6, -12.4, 3.2, -12.6, -0.7])
		art.fill(Color("935635"), [-10, -2.8, -7.2, -3, -5.2, 0, -6, 4, -9, 5.3, -11.7, 2.6, -11.6, 0], BRASS)
		art.fill(Color("394345"), [-9.1, -1, -7.2, -0.3, -7, 2.8, -9.5, 3.4, -10.3, 0.5])
		art.fill(FIRE, [-10.9, 0.2, -9.3, -2, -7.4, -1.6, -9, -1])
	else:
		art.fill(Color("3c3131"), [-13, -10.6, -10, -10, -6.7, 5.9, -9, 7.1])
		art.fill(Color("a75832"), [-12, -10.2, -10.6, -9.7, -7.4, 5.6, -8.4, 6], BRASS)
		art.fill(Color("374348"), [-16.6, -10.5, -9, -13.7, -6.2, -12.9, -8.5, -10.8, -16, -9.1], MOON)
		art.fill(Color("664230"), [-13, -5.4, -6.4, -5, -5.7, 2.8, -10.5, 5.5, -13.7, 4], Color("a17248"))
		art.fill(BRASS, [-13.1, -4.6, -6.4, -3.8, -6.3, -2.5, -13, -3.3])


func _rim(front: bool) -> ArrayMesh:
	var art: Wash = Wash.new()
	if front:
		art.fill(Color.WHITE, [6, -26.5, 9.4, -23, 10.7, -17.2, 9.1, -11, 9.5, -18.6, 8.6, -22.5])
		art.fill(Color.WHITE, [8.6, -5, 11.7, 4.7, 8.1, 6.1, 10.5, 4.1])
	else:
		art.fill(Color.WHITE, [-9, -22, -6.2, -26, -1.7, -27.5, -5.8, -24.3])
		art.fill(Color.WHITE, [-10, -19, -8.4, -8.2, -9.5, -9.6])
		art.fill(Color.WHITE, [-8.8, -4.5, -10.9, 5.9, -7.2, 7.4, -12.1, 6.6])
	return art.bake()


func _portrait(index: int) -> ArrayMesh:
	var art: Wash = Wash.new()
	_hair(art, index)
	art.fill(Color("412d2d"), [-3.7, -10.2, 1.6, -14, 5.6, -12, 6.8, -9.7,
		6.7, -8.1, 8.9, -5.3, 7.2, -4.6, 7.3, -3.1, 6.7, -2.1, 6.2, -0.1,
		3.2, 0.6, -1.1, -1.7, -3.5, -4.8])
	art.fill(SKIN[index], [-2.6, -9.6, 2.1, -13.4, 5.1, -11.9, 6.2, -9.6, 6, -7.8,
		8.1, -5.5, 6.2, -5.1, 6.7, -3.4, 5.9, -0.8, 3.2, -0.2, 0.1, -2.2, -2.5, -5.2], Color("ffd099"))
	art.fill(Color("974e39"), [-2.3, -8.9, 0.7, -9.5, 0.4, -7.3, 1.9, -5, 0.9, -2.1, -1, -3.2])
	art.fill(Color("e98856"), [0.1, -6, 2.5, -7.1, 4.7, -5.6, 2, -3.5, 0.7, -4.4], Color("f8bf85"))
	art.fill(Color("733f36"), [1.4, -9, 5.4, -9.6, 5.9, -8.1, 3.8, -7.6])
	art.fill(HAIR, [1.1, -9.3, 2.4, -10.3, 5.8, -9.8, 6, -8.9, 3.1, -9.4])
	art.fill(Color("ffdc9f"), [2.7, -8, 5.6, -8.5, 5.3, -7.4, 4, -7.2])
	art.fill(INK, [2.3, -8, 5.6, -8.7, 5.3, -7.2, 4.2, -7.2, 4.1, -7.9])
	art.fill(FIRE, [5.8, -8.1, 8.2, -5.5, 7, -5.3, 6, -6.6])
	art.fill(Color("834231"), [5.3, -5.6, 7.2, -5.2, 6, -4.7])
	art.fill(Color("7a382c"), [3.9, -3.4, 6.8, -3.9, 6.4, -3.1])
	art.fill(Color("ffcb91"), [4.3, -1.4, 6.3, -2.1, 5.8, -0.8])
	art.fill(Color("753e31"), [-4.7, -7.8, -2.7, -8.5, -1.4, -7.3, -1.2, -4.3, -2.8, -3.5, -4.6, -5.1])
	art.fill(SKIN[index], [-4.3, -7.2, -2.7, -7.8, -1.8, -6.9, -2, -4.5, -3.1, -4.4, -4.2, -5.7], Color("f6b984"))
	art.fill(Color("964f39"), [-3.7, -6.6, -2.8, -7, -2.2, -6.2, -3, -5, -3, -6.3])
	if index == HENG:
		art.fill(Color("35383a"), [-1.1, -6.9, 1.7, -2.5, 4.5, -1, 6.7, -2, 6.1, 2.9,
			4.7, 6.5, 3.6, 4.2, 3.2, 5.3, 0, 1.3], Color("828382"))
		art.fill(Color("acb0a5"), [-0.4, -4, 1.6, -1.5, 3.1, 3.2, 1.1, 0.4])
		art.fill(MOON, [5.1, 0.1, 6.3, -0.9, 5.1, 3.8, 4.5, 5.4])
		art.fill(Color("3b3935"), [2.1, -2.2, 4.7, -4.7, 7.1, -4.3, 7.8, -2.7, 5.2, -3.3])
		art.fill(Color("b6b3a1"), [0.7, -9.6, 2.1, -10.8, 5.1, -10.1, 2.4, -10.1])
	elif index == LIANG:
		art.fill(HAIR, [-3.8, -10.1, 1, -13.8, 3.7, -13.1, 1, -11.7, -1.2, -8.4, -1.3, -5.1, -2.6, -8.6])
		art.fill(Color("924533"), [0.5, -5.4, 2.3, -5.1, 1.9, -4.6])
	else:
		art.fill(Color("583e36"), [-1, -4.6, 2.2, -1.5, 6.6, -1.3, 6.2, 0.4, 3, 1.4, -0.4, -1])
		art.fill(HAIR, [1.5, -1.8, 3.8, -1, 6.4, -0.9, 5.4, 0.4, 3, 0.1])
		art.fill(Color("643728"), [0, -6.8, 2.4, -6, 1.2, -5.7])
		art.fill(Color("feb974"), [3.1, -11.7, 5.6, -11.1, 5.9, -10.3])
	return art.bake()


func _hair(art: Wash, index: int) -> void:
	art.fill(HAIR, [-7.5, -11.4, -5.4, -14.7, -1.2, -16.2, 3.5, -15.6,
		6.1, -13.2, 6.6, -10.4, 1.1, -11.2, -1.4, -3.8, -5.6, -1, -5.2, -3.4, -7.3, -5.9])
	art.fill(Color("34434b"), [-6.7, -11.3, -3.3, -14.7, 0.5, -15.3, 5, -13.4, -0.4, -13.5, -5.4, -9])
	if index == HENG:
		art.fill(HAIR, [-9.3, -16, -8.4, -18.7, -5, -19.6, -2.1, -18, -2.2, -15.4, -5.7, -13.3, -8.5, -14])
		art.fill(Color("677780"), [-8.3, -16.5, -7.1, -18, -4.9, -18.5, -3, -16.9, -6, -17.2])
		art.fill(BRASS, [-7.3, -14.7, -3.3, -16.8, -2, -15.3, -6.5, -13.8])
		art.fill(Color("daba7a"), [-11.6, -17.6, -10.1, -18.2, 0.2, -14.9, -0.6, -14.3])
		art.fill(Color("919895"), [-7.4, -12, -3.3, -14.9, 2.3, -14.6, -2.6, -13.8])
		art.fill(Color("8f9086"), [-6.7, -8.2, -2.4, -12.4, 0.7, -12.8, -2.8, -10.3, -5.4, -5.4])
		art.fill(MOON, [-6.3, -8.7, -4.4, -11, -2.2, -11.9, -4.4, -10.2])
	elif index == LIANG:
		art.fill(HAIR, [-8.1, -16.3, -7.8, -19.2, -5, -21, -1.4, -20.6, 0.6, -18.2, -1.6, -15, -5, -14.2])
		art.fill(Color("475861"), [-7.1, -18.4, -5.4, -20, -2.5, -20, -0.6, -18.6, -4, -19.2])
		art.fill(Color("275653"), [-7, -15.6, -2.3, -17.3, -0.6, -15.5, -6.7, -13.6], Color("9dceaf"))
		art.fill(Color("286160"), [-5.5, -15.1, -9, -11.3, -14.6, -9.1, -19.2, -5.1, -15.4, -6.3,
			-16, -4.4, -11.4, -7.1, -8, -8.7, -4.3, -13.6], Color("98cabc"))
		art.fill(MOON, [-14.3, -8.9, -9.5, -11.1, -6.5, -13.7, -9.3, -10.1])
		art.fill(Color("558e81"), [-7, -11.4, -8.2, -6.4, -12.6, -2.6, -9.3, -3.5, -6, -7])
	else:
		art.fill(HAIR, [-10.6, -11.9, -9.4, -15.1, -6.6, -16.4, -3, -15.1, -5, -11.1, -8.4, -9.9])
		art.fill(Color("793f31"), [-9.6, -10.6, -9, -14.2, -5.1, -17, 1.7, -16.9, 5.8, -14.6, 6.7, -11.8, -2, -11.6, -6.7, -8.9], Color("c38750"))
		art.fill(Color("e9bb79"), [-8.6, -11.7, -2.5, -14.3, 5.7, -13.9, 6.4, -12.4, -2.4, -12.9])
		art.fill(Color("854131"), [-9.2, -12.9, -13.9, -9.6, -12, -9.8, -14.1, -6.2, -9.6, -7.7, -6.6, -11.6], Color("ba7143"))
		art.fill(BRASS, [-10.5, -11.7, -8, -13.4, -6.2, -11.7, -8, -10.1])
