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
const RIBBON_U: Array[float] = [0.14, 0.34, 0.54, 0.74, 0.89]
const PLUME_W: Array[float] = [0.68, 0.96, 1.00, 0.78, 0.42]
const SILK_W: Array[float] = [0.76, 1.00, 0.92, 0.68, 0.36]
const HORN_W: Array[float] = [0.92, 0.76, 0.58, 0.38, 0.20]
const MASK: Array[Vector2] = [
	Vector2(0.0, -11.5), Vector2(6.8, -10.2), Vector2(11.4, -6.2),
	Vector2(13.2, -1.0), Vector2(15.4, 2.2), Vector2(11.8, 5.6),
	Vector2(7.6, 8.8), Vector2(0.0, 11.2), Vector2(-7.6, 8.8),
	Vector2(-11.8, 5.6), Vector2(-15.4, 2.2), Vector2(-13.2, -1.0),
	Vector2(-11.4, -6.2), Vector2(-6.8, -10.2),
]
const TORSO_SHAPE: Array[Vector2] = [
	Vector2(0.0, -7.5), Vector2(9.2, -5.8), Vector2(11.6, 1.2),
	Vector2(9.4, 9.2), Vector2(4.5, 13.0), Vector2(0.0, 14.2),
	Vector2(-4.5, 13.0), Vector2(-9.4, 9.2), Vector2(-11.6, 1.2),
	Vector2(-9.2, -5.8),
]
const CHEST_SHAPE: Array[Vector2] = [
	Vector2(0.0, -5.0), Vector2(5.6, -2.5), Vector2(6.8, 3.6),
	Vector2(4.2, 9.4), Vector2(0.0, 11.4), Vector2(-4.2, 9.4),
	Vector2(-6.8, 3.6), Vector2(-5.6, -2.5),
]
const CROWN_CAP: Array[Vector2] = [
	Vector2(0.0, -12.4), Vector2(7.6, -10.8), Vector2(12.2, -6.4),
	Vector2(13.0, -2.4), Vector2(9.0, -5.8), Vector2(4.2, -7.8),
	Vector2(0.0, -5.4), Vector2(-4.2, -7.8), Vector2(-9.0, -5.8),
	Vector2(-13.0, -2.4), Vector2(-12.2, -6.4), Vector2(-7.6, -10.8),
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
var _mask_loop: PackedVector2Array = PackedVector2Array()
var _glaze: PackedColorArray = PackedColorArray()
var _torso: PackedVector2Array = PackedVector2Array()
var _torso_loop: PackedVector2Array = PackedVector2Array()
var _torso_col: PackedColorArray = PackedColorArray()
var _chest: PackedVector2Array = PackedVector2Array()
var _chest_col: PackedColorArray = PackedColorArray()
var _cap: PackedVector2Array = PackedVector2Array()
var _cap_col: PackedColorArray = PackedColorArray()
var _rib_pts: PackedVector2Array = PackedVector2Array()
var _rib_loop: PackedVector2Array = PackedVector2Array()
var _rib_cols: PackedColorArray = PackedColorArray()
var _spine_pts: PackedVector2Array = PackedVector2Array()
var _quad_pts: PackedVector2Array = PackedVector2Array()
var _quad_loop: PackedVector2Array = PackedVector2Array()
var _quad_cols: PackedColorArray = PackedColorArray()
var _ray: PackedVector2Array = PackedVector2Array()
var _light: PackedColorArray = PackedColorArray()
var _pal_jade: _Palette = _Palette.new(
	Color("0b1929"), Color("163d4a"), Color("5fe3b9"),
	Color("e9fff6"), Color("ffd46b"), Color("ffcf5a"))
var _pal_dawn: _Palette = _Palette.new(
	Color("14172b"), Color("2f2540"), Color("ffbe83"),
	Color("fff1df"), Color("ffd672"), Color("ffde7a"))
var _pal_kiln: _Palette = _Palette.new(
	Color("110e1c"), Color("281c2b"), Color("fc633c"),
	Color("ffece0"), Color("ffca58"), Color("ffe584"))
var _pal_abyss: _Palette = _Palette.new(
	Color("0a0e24"), Color("1d1e46"), Color("8785ed"),
	Color("eceeff"), Color("ffe29a"), Color("ffd878"))
var _pal_heaven: _Palette = _Palette.new(
	Color("0d1a30"), Color("1d375b"), Color("ace3ff"),
	Color("f2fbff"), Color("ffd873"), Color("ffd162"))
var _room: String = ""
var level: int = 0
var drawn: int = 0
var _last_time: float = 0.0
var _wind: float = 0.0
var _travel: float = 0.0


func _init() -> void:
	_stroke.resize(10)
	_dye.resize(10)
	_mask.resize(MASK.size())
	_mask_loop.resize(MASK.size() + 1)
	_glaze.resize(MASK.size())
	_torso.resize(TORSO_SHAPE.size())
	_torso_loop.resize(TORSO_SHAPE.size() + 1)
	_torso_col.resize(TORSO_SHAPE.size())
	_chest.resize(CHEST_SHAPE.size())
	_chest_col.resize(CHEST_SHAPE.size())
	_cap.resize(CROWN_CAP.size())
	_cap_col.resize(CROWN_CAP.size())
	_rib_pts.resize(12)
	_rib_loop.resize(13)
	_rib_cols.resize(12)
	_spine_pts.resize(7)
	_quad_pts.resize(4)
	_quad_loop.resize(5)
	_quad_cols.resize(4)
	_ray.resize(4)
	_light.resize(4)


func _palette_for(biome: String) -> _Palette:
	match biome:
		"dawn":
			return _pal_dawn
		"kiln":
			return _pal_kiln
		"abyss":
			return _pal_abyss
		"heaven":
			return _pal_heaven
		_:
			return _pal_jade


func _cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, u: float) -> Vector2:
	var inv: float = 1.0 - u
	var inv2: float = inv * inv
	var u2: float = u * u
	return p0 * (inv2 * inv) + p1 * (3.0 * inv2 * u) + p2 * (3.0 * inv * u2) + p3 * (u2 * u)


func _cubic_tan(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, u: float) -> Vector2:
	var inv: float = 1.0 - u
	return (p1 - p0) * (3.0 * inv * inv) + (p2 - p1) * (6.0 * inv * u) + (p3 - p2) * (3.0 * u * u)


func _tri_lerp(c0: Color, c1: Color, c2: Color, u: float) -> Color:
	if u < 0.5:
		return c0.lerp(c1, u * 2.0)
	return c1.lerp(c2, (u - 0.5) * 2.0)


func _ribbon(c: CanvasItem, p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2,
		width: float, profile: Array[float], c0: Color, c1: Color, c2: Color,
		outline: Color, outline_w: float, sheen: Color = Color(0.0, 0.0, 0.0, 0.0),
		sheen_shift: float = 0.35, sheen_w: float = 0.0) -> void:
	if p0.distance_squared_to(p3) < 0.25 or width <= 0.05:
		return
	var fallback: Vector2 = (p3 - p0).normalized()
	_rib_pts[0] = p0
	_rib_pts[6] = p3
	_rib_cols[0] = c0
	_rib_cols[6] = c2
	_spine_pts[0] = p0
	_spine_pts[6] = p3
	for index: int in range(5):
		var u: float = RIBBON_U[index]
		var center: Vector2 = _cubic(p0, p1, p2, p3, u)
		var tangent: Vector2 = _cubic_tan(p0, p1, p2, p3, u)
		if tangent.length_squared() < 0.0001:
			tangent = fallback
		else:
			tangent = tangent.normalized()
		var normal: Vector2 = Vector2(-tangent.y, tangent.x)
		var hw: float = width * profile[index]
		_rib_pts[1 + index] = center + normal * hw
		_rib_pts[11 - index] = center - normal * hw
		var col: Color = _tri_lerp(c0, c1, c2, u)
		_rib_cols[1 + index] = col
		_rib_cols[11 - index] = col
		_spine_pts[1 + index] = center + normal * (hw * sheen_shift)
	c.draw_polygon(_rib_pts, _rib_cols)
	if sheen_w > 0.05 and sheen.a > 0.01:
		c.draw_polyline(_spine_pts, sheen, sheen_w, true)
	if outline_w > 0.05 and outline.a > 0.01:
		for index: int in range(12):
			_rib_loop[index] = _rib_pts[index]
		_rib_loop[12] = _rib_pts[0]
		c.draw_polyline(_rib_loop, outline, outline_w, true)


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


func _draw_antler(c: CanvasItem, base: Vector2, side: float, alert: float,
		hit: float, ink: Color, gold: Color, tip_col: Color) -> void:
	var rise: float = alert * 2.2 - hit * 2.5
	var p1: Vector2 = base + Vector2(side * 4.8, -5.2 - rise * 0.4)
	var p2: Vector2 = base + Vector2(side * 10.6, -8.5 - rise * 0.7)
	var tip: Vector2 = base + Vector2(side * (9.2 - alert * 0.8), -15.6 - rise)
	_ribbon(c, base, p1, p2, tip, 2.35, HORN_W,
			gold.darkened(0.18), gold, tip_col, ink, 1.45,
			Color(MOON, 0.75), -0.35 * side, 0.75)
	var fork: Vector2 = _cubic(base, p1, p2, tip, 0.48)
	var tine_c1: Vector2 = fork + Vector2(side * 3.8, -2.0)
	var tine_c2: Vector2 = fork + Vector2(side * 6.8, -4.6)
	var tine_tip: Vector2 = fork + Vector2(side * 7.6, -8.2 - rise * 0.4)
	_ribbon(c, fork, tine_c1, tine_c2, tine_tip, 1.35, HORN_W,
			gold, tip_col, MOON, ink, 1.25)


func _draw_ear(c: CanvasItem, head: Vector2, side: float, alert: float,
		hit: float, sway: float, ripple: float, ink: Color, coat: Color,
		tint: Color, glaze: Color, rim: Color) -> void:
	var ear_base: Vector2 = head + Vector2(side * 9.5, -5.5 + hit * 1.4)
	var tip: Vector2 = head + Vector2(
		side * (26.5 - alert * 3.2 + hit * 3.5 + sway * 1.4),
		-19.5 - alert * 3.8 + hit * 8.2 + ripple * 1.2)
	var c1: Vector2 = ear_base + Vector2(side * 7.0, -7.8 - alert * 1.6 + hit * 2.5)
	var c2: Vector2 = tip + Vector2(-side * 5.2, 2.5 + hit * 1.8)
	_ribbon(c, ear_base, c1, c2, tip, 6.2, PLUME_W,
			coat, coat.lerp(tint, 0.45), tint.lerp(rim, 0.45),
			ink, 2.05, Color(rim, 0.72), 0.55 * side, 0.95)
	var in_base: Vector2 = ear_base + Vector2(side * 2.0, 0.8)
	var in_tip: Vector2 = ear_base.lerp(tip, 0.78) + Vector2(0.0, 1.2)
	var ic1: Vector2 = in_base + Vector2(side * 5.2, -4.4 - alert * 1.0 + hit * 2.0)
	var ic2: Vector2 = in_tip + Vector2(-side * 3.5, 2.0)
	_ribbon(c, in_base, ic1, ic2, in_tip, 2.75, PLUME_W,
			tint.lerp(coat, 0.35), glaze.lerp(tint, 0.35), glaze,
			Color(ink, 0.45), 0.8)
	var tuft_tip: Vector2 = tip + Vector2(side * (4.4 + ripple * 1.0), -2.2 - alert * 1.2 + hit * 2.2)
	_ribbon(c, tip - Vector2(side * 2.0, -1.0),
			tip + Vector2(side * 1.2, -1.6),
			tuft_tip - Vector2(side * 1.0, -0.8),
			tuft_tip, 1.45, PLUME_W, tint, rim, MOON, ink, 1.1)


func _draw_tail(c: CanvasItem, core: Vector2, t: float, motion: float,
		alert: float, hit: float, sway: float, ripple: float,
		ink: Color, coat: Color, tint: Color, rim: Color) -> void:
	var root: Vector2 = core + Vector2(0.0, 15.0)
	var curl: float = sway * 4.5
	var lift: float = alert * 3.2 - hit * 3.0
	var left_tip: Vector2 = core + Vector2(-19.5 + curl * 0.65, 22.5 - lift * 0.7 + ripple * 2.0)
	_ribbon(c, root + Vector2(-3.0, 0.0),
			core + Vector2(-10.0 + curl * 0.3, 28.5),
			core + Vector2(-21.5 + curl * 0.5, 29.0),
			left_tip, 5.2, PLUME_W,
			coat, coat.lerp(tint, 0.6), rim,
			ink, 1.8, Color(MOON, 0.62), 0.45, 0.9)
	var low_tip: Vector2 = core + Vector2(2.5 + curl * 0.85, 33.0 - hit * 3.2)
	_ribbon(c, root + Vector2(0.0, 2.0),
			core + Vector2(-5.5 + curl * 0.4, 24.5),
			core + Vector2(6.5 + curl * 0.6, 28.5),
			low_tip, 4.4, PLUME_W,
			coat.darkened(0.15), tint, rim.lerp(MOON, 0.45),
			ink, 1.65)
	var main_tip: Vector2 = core + Vector2(23.5 + curl * 0.85 + alert * 2.2, 12.5 - lift + ripple * 2.4)
	_ribbon(c, root + Vector2(2.5, 0.0),
			core + Vector2(11.5 + curl * 0.35, 32.5 - hit * 2.0),
			core + Vector2(27.5 + curl * 0.65, 26.0 - lift * 0.5),
			main_tip, 7.2, PLUME_W,
			coat, tint, rim.lerp(MOON, 0.55),
			ink, 2.1, Color(MOON, 0.78), -0.42, 1.15)
	if level < 2:
		var mote_count: int = 4 if level == 0 else 2
		var mote_alpha: float = 1.0 if level == 0 else 0.55
		for index: int in range(mote_count):
			var age: float = fposmod(t * (0.58 if level == 0 else 0.32) + float(index) * (1.0 / float(mote_count)), 1.0)
			var anchor: Vector2 = main_tip if (index % 2 == 0) else left_tip
			var side_drift: float = (1.0 if (index % 2 == 0) else -1.0) * (3.0 + 7.0 * age)
			var rise: float = 12.0 + 4.0 * sin(t * 2.6 + float(index) * 2.3) * motion
			var mote: Vector2 = anchor + Vector2(side_drift, -2.0 - age * rise)
			var env: float = 4.0 * age * (1.0 - age) * mote_alpha
			c.draw_circle(mote, 2.9 - age * 1.2, Color(tint, env * 0.28), true, -1.0, true)
			c.draw_circle(mote, 1.45 - age * 0.65, Color(MOON, env * 0.92), true, -1.0, true)


func _draw_eyes(c: CanvasItem, head: Vector2, alert: float, hit: float,
		flare: float, ink: Color, iris_col: Color, rim: Color) -> void:
	for side: float in SIDES:
		var inner: Vector2 = head + Vector2(side * 3.2, 2.0)
		var center: Vector2 = head + Vector2(side * 7.4, 0.3)
		var outer: Vector2 = head + Vector2(side * (12.6 + alert * 0.8), -2.4 - alert * 1.5)
		if hit > 0.38:
			var wince: PackedVector2Array = PackedVector2Array([
				inner + Vector2(side * 0.8, -1.2),
				center + Vector2(side * 0.5, 0.4),
				outer + Vector2(-side * 1.4, 1.8),
			])
			c.draw_polyline(wince, ink, 2.6, true)
			c.draw_polyline(wince, Color(MOON, hit), 1.0, true)
			continue
		var open_scale: float = 1.0 - hit * 1.55
		var lid_top: Vector2 = center + Vector2(0.0, -3.1 * open_scale - alert * 0.35)
		var lid_bot: Vector2 = center + Vector2(0.0, 2.4 * open_scale)
		_quad_pts[0] = inner
		_quad_pts[1] = lid_top
		_quad_pts[2] = outer
		_quad_pts[3] = lid_bot
		_quad_cols[0] = ink
		_quad_cols[1] = ink
		_quad_cols[2] = ink
		_quad_cols[3] = ink
		c.draw_polygon(_quad_pts, _quad_cols)
		var iris_r_y: float = (2.25 + alert * 0.35) * open_scale
		_quad_pts[0] = inner.lerp(center, 0.32)
		_quad_pts[1] = center + Vector2(0.0, -iris_r_y)
		_quad_pts[2] = outer.lerp(center, 0.24)
		_quad_pts[3] = center + Vector2(0.0, iris_r_y * 0.82)
		var iris_top: Color = iris_col.lerp(VERMILION, flare * 0.55)
		var iris_bot: Color = iris_col.lerp(MOON, 0.42 + flare * 0.2)
		_quad_cols[0] = iris_top
		_quad_cols[1] = iris_top
		_quad_cols[2] = iris_bot
		_quad_cols[3] = iris_bot
		c.draw_polygon(_quad_pts, _quad_cols)
		var pupil_w: float = lerpf(1.35, 0.95, flare)
		c.draw_line(
			center + Vector2(0.0, -iris_r_y * 0.78),
			center + Vector2(0.0, iris_r_y * 0.72),
			ink, pupil_w, true)
		c.draw_circle(center + Vector2(-side * 1.15, -iris_r_y * 0.38), 0.95, MOON, true, -1.0, true)
		c.draw_circle(center + Vector2(side * 1.2, iris_r_y * 0.26), 0.48, Color(MOON, 0.75), true, -1.0, true)
		var lash: PackedVector2Array = PackedVector2Array([
			inner + Vector2(-side * 0.5, 0.3),
			lid_top + Vector2(0.0, -0.35),
			outer + Vector2(side * 1.8, -1.1 - alert * 0.8),
		])
		c.draw_polyline(lash, ink, 1.95, true)
		c.draw_line(inner + Vector2(side * 0.8, 1.0), lid_bot + Vector2(side * 1.5, 0.2), Color(ink, 0.72), 1.0, true)
		if flare > 0.04:
			var streak_tip: Vector2 = outer + Vector2(side * (9.5 + flare * 8.0), -4.5 - flare * 2.5)
			_ribbon(c, outer,
					outer + Vector2(side * 3.5, -1.0),
					streak_tip - Vector2(side * 2.5, -0.5),
					streak_tip, 1.45 * flare, SILK_W,
					Color(GOLD, flare * 0.9), Color(rim, flare * 0.55), Color(VERMILION, 0.0),
					Color(0.0, 0.0, 0.0, 0.0), 0.0)


func spirit(c: CanvasItem, p: Vector2, t: float, biome: String, mood: float, hurt: float) -> void:
	var pal: _Palette = _palette_for(biome)
	var alert: float = clampf(mood, 0.0, 1.0)
	var hit: float = clampf(hurt, 0.0, 1.0)
	var motion: float = 1.0 if level == 0 else (0.35 if level == 1 else 0.0)
	var breath: float = sin(t * 2.6) * motion
	var sway: float = sin(t * 3.4) * motion
	var ripple: float = cos(t * 4.8) * motion
	var flare: float = alert * (0.86 + 0.14 * sin(t * 6.0) * motion)
	var ink: Color = pal.ink.lerp(pal.tint, hit * 0.28)
	var coat: Color = pal.coat.lerp(MOON, hit * 0.62)
	var tint: Color = pal.tint.lerp(MOON, hit * 0.52)
	var glaze: Color = pal.glaze.lerp(MOON, hit * 0.72)
	var rim: Color = pal.tint.lerp(pal.accent, 0.35 + flare * 0.55).lerp(MOON, hit * 0.85)
	var gold: Color = pal.accent.lerp(GOLD, 0.45 + flare * 0.35).lerp(MOON, hit * 0.75)

	var recoil_x: float = sin(t * 28.0) * hit * 1.5 * (1.0 if level < 2 else 0.0)
	var hover_y: float = breath * 2.4 - hit * 3.0 - alert * 1.4
	var core: Vector2 = p + Vector2(recoil_x, hover_y)
	var head: Vector2 = core + Vector2(0.0, -7.5 - alert * 1.0 + hit * 1.5)
	var chest: Vector2 = core + Vector2(0.0, 9.2 + breath * 0.5)

	# 1. Atmospheric aura & subtle contrast halo behind silhouette
	c.draw_circle(core, 28.5 + flare * 5.0, Color(rim, 0.075 + flare * 0.085), true, -1.0, true)
	c.draw_circle(core + Vector2(0.0, 2.0), 20.5, Color(pal.ink, 0.24 * (1.0 - hit * 0.5)), true, -1.0, true)
	var ring_alpha: float = 0.16 + flare * 0.34 + hit * 0.25
	c.draw_arc(head + Vector2(0.0, -3.5), 18.5 + flare * 1.8, PI * 1.06, PI * 1.94, 24,
			Color(gold, ring_alpha), 1.35, true)

	# 2. Flowing Dunhuang celestial silk ribbons (仙袂飘带)
	for side: float in SIDES:
		var r_wave: float = sin(t * 3.8 + side * 0.9) * 3.0 * motion
		var r_tip_w: float = cos(t * 4.6 + side * 1.2) * 2.4 * motion
		var r_start: Vector2 = core + Vector2(side * 9.0, 1.5)
		var r_c1: Vector2 = core + Vector2(side * (21.0 + flare * 2.0), -4.5 + r_wave - alert * 2.5)
		var r_c2: Vector2 = core + Vector2(side * (31.5 + flare * 3.0), 5.5 - r_wave * 0.8 - alert * 2.0)
		var r_tip: Vector2 = core + Vector2(side * (36.5 + flare * 3.5 + r_tip_w * 0.5), -1.5 + r_tip_w - alert * 4.2)
		_ribbon(c, r_start, r_c1, r_c2, r_tip, 3.2, SILK_W,
				Color(tint, 0.82), Color(rim, 0.88), Color(MOON, 0.62),
				Color(ink, 0.78), 1.3, Color(GOLD, 0.78), -0.4 * side, 0.75)

	# 3. Layered sculpted spirit tail & motes
	_draw_tail(c, core, t, motion, alert, hit, sway, ripple, ink, coat, tint, rim)

	# 4. Agile beast torso & jade-porcelain chest shield
	var torso_top: Color = coat.lerp(tint, 0.22)
	var torso_bot: Color = ink.lerp(coat, 0.55)
	for index: int in range(TORSO_SHAPE.size()):
		var pt: Vector2 = TORSO_SHAPE[index]
		_torso[index] = chest + Vector2(pt.x * (1.0 + flare * 0.04), pt.y)
		_torso_loop[index] = _torso[index]
		var grad: float = clampf((pt.y + 7.5) / 21.7, 0.0, 1.0)
		_torso_col[index] = torso_top.lerp(torso_bot, grad)
	_torso_loop[TORSO_SHAPE.size()] = _torso[0]
	c.draw_polygon(_torso, _torso_col)
	c.draw_polyline(_torso_loop, ink, 2.2, true)
	var chest_bot: Color = glaze.lerp(tint, 0.34)
	for index: int in range(CHEST_SHAPE.size()):
		var pt: Vector2 = CHEST_SHAPE[index]
		_chest[index] = chest + pt
		var grad: float = clampf((pt.y + 5.0) / 16.4, 0.0, 1.0)
		_chest_col[index] = MOON.lerp(chest_bot, grad)
	c.draw_polygon(_chest, _chest_col)
	c.draw_arc(chest + Vector2(0.0, 2.5), 4.2, PI * 0.18, PI * 0.82, 10, Color(gold, 0.88), 1.15, true)
	_diamond(c, chest + Vector2(0.0, 1.8), 2.1, 2.8, MOON, gold, ink, 0.9)

	# 5. Layered auspicious cloud-mane collar (瑞云肩鬃)
	for side: float in SIDES:
		var m_flow: float = sin(t * 3.6 + side * 0.7) * 1.4 * motion
		var m_root: Vector2 = chest + Vector2(side * 6.5, -5.8)
		var m_tip: Vector2 = chest + Vector2(side * (21.5 + flare * 2.5), -1.0 - alert * 2.8 + m_flow)
		_ribbon(c, m_root,
				chest + Vector2(side * 15.0, -8.0 - alert * 1.5),
				chest + Vector2(side * 22.0, 4.0 + m_flow),
				m_tip, 4.9, PLUME_W,
				coat, coat.lerp(tint, 0.65), rim,
				ink, 1.9, Color(gold, 0.78), -0.45 * side, 0.95)
		var ruff_tip: Vector2 = chest + Vector2(side * (15.5 + flare * 1.8), 5.2 + m_flow * 0.6 - alert * 1.4)
		_ribbon(c, chest + Vector2(side * 5.0, -3.5),
				chest + Vector2(side * 11.5, 1.5),
				chest + Vector2(side * 16.5, 7.8),
				ruff_tip, 3.6, PLUME_W,
				glaze.lerp(tint, 0.25), tint.lerp(glaze, 0.45), MOON,
				ink, 1.55)

	# 6. Tucked sculpted forepaws (收拢灵爪)
	for side: float in SIDES:
		var paw_pos: Vector2 = chest + Vector2(
			side * (7.2 + alert * 1.6 - hit * 1.2),
			6.4 - alert * 2.2 + hit * 1.5 + breath * 0.35)
		var paw_tip: Vector2 = paw_pos + Vector2(-side * (2.6 - alert * 1.0), 4.2 - alert * 1.0)
		_ribbon(c, paw_pos + Vector2(side * 1.6, -2.5),
				paw_pos + Vector2(side * 1.8, 1.4),
				paw_pos + Vector2(-side * 0.8, 3.8),
				paw_tip, 2.7, PLUME_W,
				coat.lerp(glaze, 0.35), glaze, MOON, ink, 1.65)
		c.draw_circle(paw_tip + Vector2(side * 0.6, -0.5), 1.05, Color(gold, 0.85), true, -1.0, true)

	# 7. Long swept ears & branching gold-jade antlers + floating spirit pearl
	for side: float in SIDES:
		_draw_ear(c, head, side, alert, hit, sway, ripple, ink, coat, tint, glaze, rim)
		_draw_antler(c, head + Vector2(side * 5.2, -9.8), side, alert, hit, ink, gold, rim.lerp(MOON, 0.55))
	var pearl_pos: Vector2 = head + Vector2(0.0, -21.2 - alert * 2.4 + breath * 0.85 + hit * 1.8)
	c.draw_circle(pearl_pos, 5.2 + flare * 2.2, Color(rim, 0.24 + flare * 0.22), true, -1.0, true)
	c.draw_circle(pearl_pos, 2.75 + flare * 0.45, ink, true, -1.0, true)
	c.draw_circle(pearl_pos, 1.95 + flare * 0.35, gold.lerp(MOON, 0.45), true, -1.0, true)
	c.draw_circle(pearl_pos + Vector2(-0.55, -0.6), 0.72, MOON, true, -1.0, true)

	# 8. Sculpted porcelain-jade head & velvety crown fur cap
	var face_bot: Color = glaze.lerp(tint, 0.32 + hit * 0.2)
	for index: int in range(MASK.size()):
		var pt: Vector2 = MASK[index]
		_mask[index] = head + pt
		_mask_loop[index] = _mask[index]
		var grad: float = clampf((pt.y + 11.5) / 22.7, 0.0, 1.0)
		_glaze[index] = MOON.lerp(face_bot, grad)
	_mask_loop[MASK.size()] = _mask[0]
	c.draw_polygon(_mask, _glaze)
	c.draw_polyline(_mask_loop, ink, 2.35, true)
	for index: int in range(CROWN_CAP.size()):
		var pt: Vector2 = CROWN_CAP[index]
		_cap[index] = head + pt
		var grad: float = clampf((pt.y + 12.4) / 10.0, 0.0, 1.0)
		_cap_col[index] = coat.lerp(coat.lerp(tint, 0.52), grad)
	c.draw_polygon(_cap, _cap_col)
	c.draw_polyline(PackedVector2Array([
		head + Vector2(-11.8, -5.8), head + Vector2(-6.8, -10.0),
		head + Vector2(0.0, -11.3), head + Vector2(6.8, -10.0),
		head + Vector2(11.8, -5.8),
	]), Color(MOON, 0.72), 1.0, true)

	# 9. Facial details: cheek markings, sacred lotus crest, eyes & refined muzzle
	for side: float in SIDES:
		c.draw_line(head + Vector2(side * 8.6, 5.2), head + Vector2(side * 12.8, 3.6),
				Color(tint.lerp(gold, 0.45), 0.88), 1.35, true)
		c.draw_line(head + Vector2(side * 7.6, 7.1), head + Vector2(side * 11.2, 5.8),
				Color(gold, 0.72), 1.0, true)
		c.draw_line(head + Vector2(side * 3.0, -6.2), head + Vector2(side * 7.8, -7.8 - alert * 0.8),
				Color(gold, 0.85), 1.15, true)
	var crest_col: Color = VERMILION.lerp(gold, 0.35 + hit * 0.65)
	_diamond(c, head + Vector2(0.0, -5.8), 2.3 + flare * 0.5, 3.6 + flare * 1.1,
			MOON, crest_col, ink, 1.15)
	_draw_eyes(c, head, alert, hit, flare, ink, pal.eye.lerp(MOON, hit * 0.5), rim)
	_diamond(c, head + Vector2(0.0, 4.4), 1.9, 1.35, ink, ink, Color(0.0, 0.0, 0.0, 0.0), 0.0)
	c.draw_polyline(PackedVector2Array([
		head + Vector2(-2.9, 6.7),
		head + Vector2(-1.2, 7.6),
		head + Vector2(0.0, 6.3),
		head + Vector2(1.2, 7.6),
		head + Vector2(2.9, 6.7),
	]), ink, 1.35, true)

	# 10. Hit feedback shards & shock-ring (preserved across all scenery levels)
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


class _Palette:
	var ink: Color = INK
	var coat: Color = Color("163b47")
	var tint: Color = Color("5fe3b9")
	var glaze: Color = Color("e8fff5")
	var accent: Color = GOLD
	var eye: Color = Color("ffd05c")

	func _init(p_ink: Color, p_coat: Color, p_tint: Color, p_glaze: Color,
			p_accent: Color, p_eye: Color) -> void:
		ink = p_ink
		coat = p_coat
		tint = p_tint
		glaze = p_glaze
		accent = p_accent
		eye = p_eye
