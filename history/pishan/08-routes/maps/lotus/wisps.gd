extends RefCounted

const VEINS = preload("res://maps/lotus/veins.gd")
const INK: Color = Color("101d30")
const MOON: Color = Color("fff8e1")
const GOLD: Color = Color("ffca58")
const VERMILION: Color = Color("ff7042")
const TINTS: Dictionary = {
	"jade": Color("5fe3b9"),
	"dawn": Color("ffbe83"),
	"kiln": Color("fc633c"),
	"abyss": Color("8785ed"),
	"heaven": Color("ace3ff"),
}
const SIDES: Array[float] = [-1.0, 1.0]
const BRUSH: Array[Vector3] = [
	Vector3(0.14, 0.36, 0.64), Vector3(0.36, 0.63, 0.97),
	Vector3(0.58, 0.62, 0.82), Vector3(0.81, 0.37, 0.40),
]
const MASK: Array[Vector2] = [
	Vector2(0, -16), Vector2(8, -11), Vector2(13, -11), Vector2(19, -14),
	Vector2(17, -3), Vector2(14, 6), Vector2(8, 10), Vector2(0, 17),
	Vector2(-8, 10), Vector2(-14, 6), Vector2(-17, -3), Vector2(-19, -14),
	Vector2(-13, -11), Vector2(-8, -11),
]
const SHAFTS: Dictionary = {
	"fern": Vector3(421, 211, 365),
	"falls": Vector3(70, 377, 301),
	"sun": Vector3(964, 707, 362),
	"arch": Vector3(1147, 816, 446),
	"axis": Vector3(238, 381, 383),
	"bell": Vector3(1046, 886, 264),
	"lotus": Vector3(817, 553, 481),
	"soul": Vector3(274, 509, 428),
	"bridge": Vector3(977, 733, 298),
	"summit": Vector3(560, 807, 317),
}
const BANDS: Array[Vector2] = [Vector2(0, 53), Vector2(-18, 15), Vector2(57, 4)]
const WRAP_WIDTH: float = 1320.0
const FIREFLIES: Dictionary = {
	"fern": Vector2(470, 380), "brook": Vector2(601, 298),
	"axis": Vector2(870, 266), "root": Vector2(372, 418),
	"pool": Vector2(398, 387), "lotus": Vector2(452, 315),
	"soul": Vector2(844, 423), "pearl": Vector2(938, 311),
}
const DRIPS: Dictionary = {
	"falls": Rect2(803, 32, 136, 368), "pool": Rect2(384, 45, 72, 446),
	"lotus": Rect2(704, 140, 94, 361), "soul": Rect2(521, 15, 85, 409),
	"pearl": Rect2(518, 96, 74, 396),
}

var _stroke: PackedVector2Array = PackedVector2Array()
var _dye: PackedColorArray = PackedColorArray()
var _mask: PackedVector2Array = PackedVector2Array()
var _glaze: PackedColorArray = PackedColorArray()
var _ray: PackedVector2Array = PackedVector2Array()
var _light: PackedColorArray = PackedColorArray()
var _room: String = ""
var _last_time: float = 0.0
var _wind: float = 0.0
var _travel: float = 0.0


func _init() -> void:
	_stroke.resize(10)
	_dye.resize(10)
	_mask.resize(MASK.size())
	_glaze.resize(MASK.size())
	_ray.resize(4)
	_light.resize(4)


func _plume(c: CanvasItem, base: Vector2, bend: Vector2, tip: Vector2,
		width: float, shade: Color, light: Color) -> void:
	var spine: Vector2 = tip - base
	var normal: Vector2 = spine.orthogonal().normalized()
	var arc: Vector2 = normal * (bend - base).dot(normal)
	_stroke[0] = base
	_stroke[5] = tip
	_dye[0] = shade
	_dye[5] = light
	for index in BRUSH.size():
		var section: Vector3 = BRUSH[index]
		var center: Vector2 = base + spine * section.x + arc * section.y
		var edge: Vector2 = normal * (width * section.z)
		_stroke[1 + index] = center + edge
		_stroke[9 - index] = center - edge
		_dye[1 + index] = shade.lerp(light, section.x)
		_dye[9 - index] = _dye[1 + index]
	c.draw_polygon(_stroke, _dye)


func spirit(c: CanvasItem, p: Vector2, t: float, biome: String, mood: float, hurt: float) -> void:
	var tint: Color = TINTS.get(biome, TINTS.jade)
	var alert: float = clampf(mood, 0.0, 1.0)
	var hit: float = clampf(hurt, 0.0, 1.0)
	var wave: float = sin(t * 3.6)
	var flare: float = alert * (0.82 + 0.18 * sin(t * 6.2))
	var rim: Color = tint.lerp(GOLD, flare * 0.8).lerp(MOON, hit)
	var fur: Color = INK.lerp(tint, 0.32).lerp(MOON, hit * 0.54)
	var face: Vector2 = p + Vector2(0.0, sin(t * 2.8) - 2.0 * hit)
	var tail: Vector2 = p + Vector2(5.0 + 5.0 * wave, 31.0 - 4.0 * hit)
	_plume(c, face + Vector2(0, 6), p + Vector2(-12 + 4 * wave, 20), tail, 8.0, fur, rim)
	for index in 4:
		var age: float = fposmod(t * 0.76 + index * 0.25, 1.0)
		var lift: float = 7.0 + 3.0 * sin(t * 3.0 + index * 4.0)
		var mote: Vector2 = tail + Vector2(20.0 * age - 1.0, -1.0 - age * lift)
		c.draw_circle(mote, 1.85 - age, Color(rim, 4.0 * age * (1.0 - age)))

	c.draw_circle(face, 23.0 + flare, Color(rim, 0.07 + flare * 0.10))
	c.draw_circle(face, 20.5, INK, true, -1.0, true)
	for side: float in SIDES:
		var flow: float = sin(t * 4.2 + side) * 3.0
		var crest: Vector2 = p + Vector2(side * (34.0 + 2.0 * flare), -10.0 + flow - 6.0 * alert)
		var lock: Vector2 = p + Vector2(side * (31.0 + wave * 2.0), 6.0 + flow - 6.0 * alert)
		_plume(c, face + Vector2(side * 6, -15), face + Vector2(side * 22, 5),
				crest, 7.0, INK, rim)
		_plume(c, face + Vector2(side * 9, -5), face + Vector2(side * 22, 15),
				lock, 8.0, INK, fur)
		_plume(c, face + Vector2(side * 9, 2), face + Vector2(side * 22, 12),
				p + Vector2(side * (18.0 + flow), 23.0 + side * wave * 2.0), 6.0, fur, rim)
		_plume(c, face + Vector2(side * 7, 7), face + Vector2(side * 23, 21),
				lock, 0.96, rim, MOON)
		var ear: Vector2 = p + Vector2(side * (27.0 - alert * 6.0 + wave),
				-26.0 - 5.0 * alert + side * wave + 7.0 * hit)
		_plume(c, face + Vector2(side * 8, -4), face + Vector2(side * 19, -11),
				ear, 9.0, INK, fur)
		_plume(c, face + Vector2(side * 12, -6), face + Vector2(side * 18, -14),
				ear, 4.2, tint, rim)

	var shadow: Color = tint.lerp(MOON, 0.40 + 0.60 * hit)
	for index in MASK.size():
		_mask[index] = face + MASK[index]
		_glaze[index] = MOON.lerp(shadow, (MASK[index].y + 16.0) / 33.0)
	c.draw_polygon(_mask, _glaze)
	var amber: Color = GOLD.lerp(VERMILION, flare * 0.8).lerp(MOON, hit)
	for side: float in SIDES:
		_plume(c, face + Vector2(side * 1.8, -5), face + Vector2(side * 5.2, -7),
				face + Vector2(side * 7, -12), 1.25, fur, rim)
		var eye: Vector2 = face + Vector2(side * 9.0, 0.5)
		var corner: Vector2 = face + Vector2(side * 17.0, -6.0 - 3.0 * alert)
		_plume(c, face + Vector2(side * 2, 3), eye, corner, 5.6, INK, INK)
		_plume(c, face + Vector2(side * 4, 2), eye, corner.lerp(eye, 0.24),
				(2.6 + flare) * (1.0 - 0.81 * hit), GOLD, amber)
		c.draw_circle(eye, (1.25 + 0.45 * flare) * (1.0 - 0.8 * hit), MOON)
		_plume(c, face + Vector2(side * 5, 10), face + Vector2(side * 9, 5),
				face + Vector2(side * 14, 4), 1.35, fur, tint)
		if flare > 0.01:
			var streak: Vector2 = p + Vector2(side * (24.0 + flare * 12.0), -10.0 - 3.0 * flare)
			_plume(c, eye, corner + Vector2(side * 3, 1), streak,
					1.6 * flare, Color(GOLD, flare), Color(VERMILION, 0.0))
		if hit > 0.01:
			var shard: Vector2 = p + Vector2(side * (32.0 - 7.0 * hit), 17.0 - hit * 4.0)
			_plume(c, shard - Vector2(side * 2, 3), shard, shard + Vector2(side * 3, 6),
					1.7, Color(MOON, hit), Color(GOLD, hit))
	_plume(c, face + Vector2(0, -2), face + Vector2(0, -10),
			face + Vector2(0, -19 - 5 * flare), 4.1, INK, fur)
	_plume(c, face + Vector2(0, -5), face + Vector2(0, -11),
			face + Vector2(0, -16 - 4 * flare), 2.1, amber, MOON)
	_plume(c, face + Vector2(-3.5, 6), face + Vector2(0, 8.5),
			face + Vector2(3.5, 6), 1.8, INK, INK)


func ambience(c: CanvasItem, t: float, key: String, wind: float) -> void:
	if not VEINS.ROOMS.has(key):
		return
	var target: float = clampf(wind, -1.0, 1.0)
	if key != _room or t < _last_time:
		_room = key
		_wind = target
		_travel = 0.0
	else:
		var elapsed: float = minf(t - _last_time, 0.1)
		_wind = move_toward(_wind, target, 3.2 * elapsed)
		_travel = fposmod(_travel + _wind * 136.0 * elapsed, WRAP_WIDTH * 2.0)
	_last_time = t
	var art: String = VEINS.ROOMS[key].art
	var cell: Vector2i = VEINS.ROOMS[key].cell
	var phase: float = float(cell.x * 7 + cell.y * 13)
	var tint: Color = TINTS.get(art, TINTS.jade)
	var light: Color = tint.lerp(MOON, 0.61)
	if SHAFTS.has(key):
		var shaft: Vector3 = SHAFTS[key]
		_sunbeams(c, shaft, t, light)
	for index in 16:
		var depth: float = fposmod(index * 0.618 + phase * 0.17, 1.0)
		var age: float = fposmod(t * (0.045 + depth * 0.055) + index * 0.293 + phase * 0.09, 1.0)
		var drift: float = _travel * 0.5 + 13.0 * sin(t * 0.56 + index)
		var dust: Vector2 = Vector2(
			fposmod(index * 491.3 + phase * 74.0 + drift, WRAP_WIDTH) - 20.0,
			fposmod(index * 207.6 + phase * 51.0, 573.0) + 93.0 - 91.0 * age)
		c.draw_circle(dust, 0.75 + depth * 0.86, Color(light, age * (1.0 - age) * (0.8 + depth)))
	if FIREFLIES.has(key):
		var nest: Vector2 = FIREFLIES[key]
		var count: int = 6 if key == "brook" or key == "axis" else 3
		var glow: Color = GOLD.lerp(tint, 0.25 if art == "jade" else 0.67)
		var core: Color = glow.lerp(MOON, 0.53)
		for index in count:
			var beat: float = t * (0.72 + 0.043 * index) + index * 2.4 + phase
			var pulse: float = 0.63 + 0.32 * sin(beat * 2.2)
			var fly: Vector2 = nest + Vector2(125.0 * sin(beat) + 18.0 * _wind, 42.0 * cos(beat * 1.6))
			c.draw_circle(fly, 4.0 + 2.0 * pulse, Color(glow, 0.13 * pulse))
			c.draw_circle(fly, 1.45, Color(core, pulse))
	_weather(c, t, key, art, phase, tint)


func _sunbeams(c: CanvasItem, shaft: Vector3, t: float, light: Color) -> void:
	var drift: float = 5.0 * sin(t * 0.38) + _wind * 8.0
	_light[2] = Color(light, 0.0)
	_light[3] = _light[2]
	for index in BANDS.size():
		var offset: float = BANDS[index].x
		var width: float = BANDS[index].y
		var source: Vector2 = Vector2(shaft.x + offset, -12.0)
		var end: Vector2 = Vector2(shaft.y + offset * 1.6 + drift, shaft.z)
		_ray[0] = source - Vector2(width, 0)
		_ray[1] = source + Vector2(width, 0)
		_ray[2] = end + Vector2(width * 1.65, 0)
		_ray[3] = end - Vector2(width * 1.65, 0)
		_light[0] = Color(light, 0.046 + 0.009 * sin(t * 0.53 + index))
		_light[1] = _light[0]
		c.draw_polygon(_ray, _light)


func _weather(c: CanvasItem, t: float, key: String, art: String, phase: float, tint: Color) -> void:
	var rain: bool = DRIPS.has(key)
	var sparks: bool = art == "kiln"
	var snow: bool = art == "heaven"
	var count: int = 5
	var rate: float = 0.082
	var area: Rect2 = Rect2(0, 0, 1280, 672)
	if rain:
		count = 10 if key == "falls" else 4
		rate = 0.52
		area = DRIPS[key]
	elif sparks:
		count = 12 if key == "fire" else 8
		rate = 0.20
		area = Rect2(0, 92, 1280, 492)
	elif snow:
		count = 13
		rate = 0.11
	var light: Color = tint.lerp(MOON, 0.72)
	for index in count:
		var depth: float = fposmod(index * 0.756 + phase * 0.21, 1.0)
		var age: float = fposmod(t * rate * (0.82 + 0.45 * depth) + index * 0.413 + phase * 0.33, 1.0)
		var fade: float = 4.0 * age * (1.0 - age) * (0.41 + 0.45 * depth)
		var column: float = fposmod(index * 0.618 + phase * 0.19, 1.0)
		var point: Vector2 = area.position + Vector2(column * area.size.x, age * area.size.y)
		if rain:
			point.x += 12.0 * _wind * age
			point.y -= 0.55 * age * (1.0 - age) * area.size.y
			var drop: Vector2 = Vector2(_wind * 0.5, 3.0 + 7.0 * age)
			c.draw_line(point - drop, point, Color(light, fade * 0.57), 1.1, true)
			c.draw_circle(point, 1.4, Color(light, fade))
			continue
		var sway: float = sin(t * (1.3 + depth) + index * 1.75)
		point.x = fposmod(point.x + sway * 22.0 + _travel + 20.0, WRAP_WIDTH) - 20.0
		if sparks:
			point.y = area.end.y - age * area.size.y
			var trail: Vector2 = Vector2(_wind * 2.0 + sway, -3.0 - 4.0 * depth)
			c.draw_line(point - trail, point, Color(tint, fade), 1.5, true)
			c.draw_circle(point, 1.4, Color(GOLD, fade))
		elif snow:
			c.draw_circle(point, 1.0 + 1.5 * depth, Color(light, fade), true, -1.0, true)
		else:
			var axis: Vector2 = Vector2(3.5 * sway + 2.0 * _wind, 3.6 + depth)
			_plume(c, point - axis, point + Vector2(2.0, 0.0), point + axis,
					0.65 + absf(sway) * 1.6, Color(tint, fade), Color(light, fade * 0.7))
