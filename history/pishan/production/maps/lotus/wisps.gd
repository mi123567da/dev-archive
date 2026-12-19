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
var _quad_pts: PackedVector2Array = PackedVector2Array()
var _quad_loop: PackedVector2Array = PackedVector2Array()
var _quad_cols: PackedColorArray = PackedColorArray()
var _ray: PackedVector2Array = PackedVector2Array()
var _light: PackedColorArray = PackedColorArray()
var _room: String = ""
var level: int = 0
var drawn: int = 0
var _last_time: float = 0.0
var _wind: float = 0.0
var _travel: float = 0.0


func _init() -> void:
	_stroke.resize(10)
	_dye.resize(10)
	_quad_pts.resize(4)
	_quad_loop.resize(5)
	_quad_cols.resize(4)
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
	for index: int in BRUSH.size():
		var section: Vector3 = BRUSH[index]
		var center: Vector2 = base + spine * section.x + arc * section.y
		var edge: Vector2 = normal * (width * section.z)
		_stroke[1 + index] = center + edge
		_stroke[9 - index] = center - edge
		_dye[1 + index] = shade.lerp(light, section.x)
		_dye[9 - index] = _dye[1 + index]
	c.draw_polygon(_stroke, _dye)


func _diamond(c: CanvasItem, center: Vector2, rx: float, ry: float,
		top_col: Color, bot_col: Color, outline: Color, outline_w: float) -> void:
	_quad_pts[0] = center + Vector2(0.0, -ry)
	_quad_pts[1] = center + Vector2(rx, 0.0)
	_quad_pts[2] = center + Vector2(0.0, ry)
	_quad_pts[3] = center + Vector2(-rx, 0.0)
	_quad_cols[0] = top_col
	_quad_cols[1] = top_col.lerp(bot_col, 0.45)
	_quad_cols[2] = bot_col
	_quad_cols[3] = _quad_cols[1]
	c.draw_polygon(_quad_pts, _quad_cols)
	if outline_w > 0.05 and outline.a > 0.01:
		for index: int in range(4):
			_quad_loop[index] = _quad_pts[index]
		_quad_loop[4] = _quad_pts[0]
		c.draw_polyline(_quad_loop, outline, outline_w, true)


# Six painted cels. The nose/eyes are registered to the same point, so wing
# beats never move the collision center. Rear feathers follow the shoulder arc.
const SPIRITS:=[
	preload("res://maps/lotus/spirit_0.png"),preload("res://maps/lotus/spirit_1.png"),
	preload("res://maps/lotus/spirit_2.png"),preload("res://maps/lotus/spirit_3.png"),
	preload("res://maps/lotus/spirit_4.png"),preload("res://maps/lotus/spirit_5.png")]
const BEAT:=[0,0,1,2,3,3,4,5,1]
const FACE:=[Vector2(260,252),Vector2(259,252),Vector2(260,251),Vector2(260,253),Vector2(259,253),Vector2(260,252)]
const RIM:=[Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]

func spirit(c: CanvasItem, p: Vector2, t: float, biome: String, mood: float, hurt: float) -> void:
	var alert:=clampf(mood,0.0,1.0)
	var hit:=clampf(hurt,0.0,1.0)
	var phase:=t*2.0
	var idx:int=BEAT[int(phase*BEAT.size())%BEAT.size()] if level!=2 else 2
	var motion:=1.0 if level==0 else (0.42 if level==1 else 0.0)
	var core:=p+Vector2(1.35*sin(t*29.0)*hit,(sin(phase*TAU-0.8)*1.5-2.7*hit-1.25*alert)*motion)
	var ink:=INK
	var tint:Color=TINTS.get(biome,TINTS.jade)
	var rim:=tint.lerp(VERMILION,alert).lerp(MOON,hit)
	var gold:=GOLD.lerp(MOON,hit)
	var tone:=Color.WHITE.lerp(tint,0.115).lerp(Color(1.34,0.87,0.72),alert*.75)
	var scale:=.191
	var pos:Vector2=core-FACE[idx]*scale
	var size:=Vector2.ONE*512*scale
	var tex:Texture2D=SPIRITS[idx]
	var halo:=Color("071629").lerp(Color("832619"),alert)
	if level==0:
		for side:Vector2 in RIM:
			c.draw_texture_rect(tex,Rect2(pos+side*1.25,size),false,Color(halo,.71))
	else:c.draw_texture_rect(tex,Rect2(pos+Vector2(0,1.8),size),false,Color(halo,.62))
	c.draw_texture_rect(tex,Rect2(pos,size),false,tone.lerp(Color(2.52,1.99,1.62),hit))
	if alert>0.06:
		for side:float in SIDES:
			var eye:=core+Vector2(side*4.9,-5.3)
			c.draw_circle(eye,1.75,Color(VERMILION,alert*.78),true,-1.0,true)
			c.draw_circle(eye,.86,Color(MOON,alert),true,-1.0,true)
	# Hit feedback shards & shock-ring (preserved across all scenery levels)
	if hit > 0.01:
		var ring_r: float = 20.0 + (1.0 - hit) * 16.0
		c.draw_arc(core, ring_r, 0.0, TAU, 28, Color(MOON, hit * 0.65), 1.8 * hit, true)
		for side: float in SIDES:
			var s1: Vector2 = core + Vector2(side * (25.0 + (1.0 - hit) * 10.0), -11.0 - (1.0 - hit) * 6.0)
			var s2: Vector2 = core + Vector2(side * (27.0 + (1.0 - hit) * 8.0), 12.0 + (1.0 - hit) * 5.0)
			_diamond(c, s1, 2.2 * hit, 4.2 * hit, MOON, gold, Color(ink, hit * 0.85), 1.0)
			_diamond(c, s2, 3.4 * hit, 1.8 * hit, MOON, rim, Color(ink, hit * 0.85), 1.0)


func ambience(c: CanvasItem, t: float, key: String, wind: float) -> void:
	drawn = 0
	if level == 2 or not VEINS.ROOMS.has(key):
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
	for index: int in (16 if level == 0 else 5):
		drawn += 1
		var depth: float = fposmod(index * 0.618 + phase * 0.17, 1.0)
		var age: float = fposmod(t * (0.045 + depth * 0.055) + index * 0.293 + phase * 0.09, 1.0)
		var drift: float = _travel * 0.5 + 13.0 * sin(t * 0.56 + index)
		var dust: Vector2 = Vector2(
			fposmod(index * 491.3 + phase * 74.0 + drift, WRAP_WIDTH) - 20.0,
			fposmod(index * 207.6 + phase * 51.0, 573.0) + 93.0 - 91.0 * age)
		c.draw_circle(dust, 0.75 + depth * 0.86, Color(light, age * (1.0 - age) * (0.8 + depth) * (1.0 if level == 0 else 0.5)))
	if FIREFLIES.has(key):
		var nest: Vector2 = FIREFLIES[key]
		var count: int = 6 if key == "brook" or key == "axis" else 3
		var glow: Color = GOLD.lerp(tint, 0.25 if art == "jade" else 0.67)
		var core: Color = glow.lerp(MOON, 0.53)
		for index: int in (count if level == 0 else 1):
			drawn += 1
			var beat: float = t * (0.72 + 0.043 * index) + index * 2.4 + phase
			var pulse: float = (0.63 + 0.32 * sin(beat * 2.2)) * (1.0 if level == 0 else 0.52)
			var fly: Vector2 = nest + Vector2(125.0 * sin(beat) + 18.0 * _wind, 42.0 * cos(beat * 1.6))
			c.draw_circle(fly, 4.0 + 2.0 * pulse, Color(glow, 0.13 * pulse))
			c.draw_circle(fly, 1.45, Color(core, pulse))
	_weather(c, t, key, art, phase, tint)


func _sunbeams(c: CanvasItem, shaft: Vector3, t: float, light: Color) -> void:
	var drift: float = 5.0 * sin(t * 0.38) + _wind * 8.0
	_light[2] = Color(light, 0.0)
	_light[3] = _light[2]
	for index: int in (BANDS.size() if level == 0 else 1):
		drawn += 1
		var offset: float = BANDS[index].x
		var width: float = BANDS[index].y
		var source: Vector2 = Vector2(shaft.x + offset, -12.0)
		var end: Vector2 = Vector2(shaft.y + offset * 1.6 + drift, shaft.z)
		_ray[0] = source - Vector2(width, 0)
		_ray[1] = source + Vector2(width, 0)
		_ray[2] = end + Vector2(width * 1.65, 0)
		_ray[3] = end - Vector2(width * 1.65, 0)
		_light[0] = Color(light, (0.046 + 0.009 * sin(t * 0.53 + index)) * (1.0 if level == 0 else 0.45))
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
	for index: int in (count if level == 0 else ceili(float(count) / 3.0)):
		drawn += 1
		var depth: float = fposmod(index * 0.756 + phase * 0.21, 1.0)
		var age: float = fposmod(t * rate * (0.82 + 0.45 * depth) + index * 0.413 + phase * 0.33, 1.0)
		var fade: float = 4.0 * age * (1.0 - age) * (0.41 + 0.45 * depth) * (1.0 if level == 0 else 0.55)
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
