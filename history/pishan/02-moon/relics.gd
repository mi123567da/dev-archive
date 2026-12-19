extends RefCounted

const _INK = Color("050e20")
const _IVORY = Color("fff7ce")
const _GILT = Color("ffc55a")
const _JADE = Color("89ffe0")
const _ICE = Color("d9ffff")

var _wash: GradientTexture2D = _make_wash()

# Build geometry once. Frame rendering only transforms the cached outlines.
var _star := PackedVector2Array([
	Vector2(0, -1.35), Vector2(0.21, -0.21), Vector2(1, 0), Vector2(0.21, 0.21),
	Vector2(0, 1.35), Vector2(-0.21, 0.21), Vector2(-1, 0), Vector2(-0.21, -0.21)
])
var _sight_points := PackedVector2Array([
	Vector2(3, -4), Vector2(-2, 0), Vector2(3, 4)
])
var _stone_rock := PackedVector2Array([
	Vector2(-26, -2), Vector2(-20, -18), Vector2(-7, -30), Vector2(10, -25),
	Vector2(14, -18), Vector2(22, -14), Vector2(26, 2), Vector2(19, 9),
	Vector2(16, 19), Vector2(3, 28), Vector2(-8, 22), Vector2(-14, 22), Vector2(-24, 11)
])
var _stone_crown := PackedVector2Array([
	Vector2(-20, -18), Vector2(-7, -30), Vector2(10, -25), Vector2(4, -19), Vector2(-12, -13)
])
var _stone_ridge := PackedVector2Array([
	Vector2(-7, -30), Vector2(10, -25), Vector2(4, -19)
])
var _stone_west := PackedVector2Array([
	Vector2(-26, -2), Vector2(-20, -18), Vector2(-12, -13), Vector2(-16, 2), Vector2(-24, 11)
])
var _stone_east := PackedVector2Array([
	Vector2(4, -19), Vector2(14, -18), Vector2(22, -14), Vector2(26, 2),
	Vector2(15, 6), Vector2(15, -9)
])
var _stone_heel := PackedVector2Array([
	Vector2(-15, 7), Vector2(7, 14), Vector2(3, 28), Vector2(-8, 22)
])
var _stone_face := PackedVector2Array([
	Vector2(-12, -13), Vector2(4, -19), Vector2(15, -9), Vector2(15, 6),
	Vector2(7, 14), Vector2(-7, 13), Vector2(-16, 2)
])
var _stone_cuts := PackedVector2Array([
	Vector2(-26, -2), Vector2(-20, -18), Vector2(-20, -18), Vector2(-7, -30),
	Vector2(-6, -29), Vector2(9, -25), Vector2(4, -19), Vector2(14, -18),
	Vector2(22, -14), Vector2(26, 2), Vector2(19, 9), Vector2(16, 19),
	Vector2(-24, 11), Vector2(-14, 22), Vector2(-20, -12), Vector2(-23, -3)
])
var _stone_left_crack := PackedVector2Array([
	Vector2(-20, -18), Vector2(-12, -13), Vector2(-14, -7), Vector2(-11, -4),
	Vector2(-16, 2), Vector2(-15, 7), Vector2(-23, 10)
])
var _stone_right_crack := PackedVector2Array([
	Vector2(22, -14), Vector2(15, -9), Vector2(17, -4), Vector2(13, 1),
	Vector2(15, 6), Vector2(7, 14), Vector2(9, 18), Vector2(3, 28)
])
var _stone_forks := PackedVector2Array([
	Vector2(-7, -30), Vector2(-4, -24), Vector2(-4, -24), Vector2(-8, -22),
	Vector2(-8, -22), Vector2(-7, -18), Vector2(-7, -18), Vector2(-12, -13),
	Vector2(-15, 7), Vector2(-7, 13), Vector2(-7, 13), Vector2(-4, 12),
	Vector2(-4, 12), Vector2(1, 16), Vector2(1, 16), Vector2(7, 14),
	Vector2(15, 6), Vector2(26, 2), Vector2(-16, 2), Vector2(-22, -1)
])
var _stone_crest := PackedVector2Array([
	Vector2(-10, 3), Vector2(-7, -1), Vector2(-5, 1), Vector2(0, -6),
	Vector2(5, 1), Vector2(7, -1), Vector2(10, 3)
])
var _stone_scroll := PackedVector2Array([
	Vector2(-6, 5), Vector2(-8, 5), Vector2(-8, 8), Vector2(-3, 8),
	Vector2(0, 2), Vector2(3, 8), Vector2(8, 8), Vector2(8, 5), Vector2(6, 5)
])
var _stone_crown_colors := PackedColorArray([
	Color("a16331"), _IVORY, Color("e9942b"), Color("915521"), Color("513228")
])
var _stone_ridge_colors := PackedColorArray([_IVORY, _GILT, Color("ad511d")])
var _stone_west_colors := PackedColorArray([
	Color("382431"), Color("d88437"), Color("92512a"), Color("292231"), Color("111125")
])
var _stone_east_colors := PackedColorArray([
	Color("674338"), Color("d9914c"), Color("68402e"), Color("322537"),
	Color("8e4721"), Color("362531")
])
var _stone_heel_colors := PackedColorArray([
	Color("4a3641"), Color("5a3026"), Color("211828"), Color("110f20")
])
var _stone_face_colors := PackedColorArray([
	Color("59413e"), Color("443747"), Color("201d31"), Color("120f21"),
	Color("291823"), Color("1d1929"), Color("302434")
])
var _chip_flake := PackedVector2Array([
	Vector2(-4, -2), Vector2(0, -6), Vector2(4, -2), Vector2(3, 3), Vector2(-2, 5)
])
var _chip_edge := PackedVector2Array([Vector2(-4, -2), Vector2(0, -6), Vector2(4, -2), Vector2(-1, 0)])
var _chip_shades := PackedColorArray([Color("a9541c"), _GILT, Color("683c2b"), _INK, Color("302334")])
var _chip_light := PackedColorArray([_GILT, _IVORY, Color("faab35"), Color("a55120")])
var _thorns_thorn := PackedVector2Array([
	Vector2(13, -6), Vector2(19, -10), Vector2(25, -8), Vector2(34, -13),
	Vector2(31, -4), Vector2(24, 2), Vector2(30, 4), Vector2(23, 9), Vector2(14, 7)
])
var _thorns_blood := PackedColorArray([
	Color("73082a"), Color("ff372b"), Color("f50f24"), Color("ffb45d"),
	Color("ff3420"), Color("740524"), Color("ff4127"), Color("aa0725"), Color("370e25")
])
var _thorns_barb := PackedVector2Array([
	Vector2(13, -5), Vector2(20, -8), Vector2(25, -6), Vector2(32, -11),
	Vector2(27, -3), Vector2(21, 1), Vector2(27, 4), Vector2(21, 7), Vector2(14, 6)
])
var _thorns_scars := PackedVector2Array([
	Vector2(34, -13), Vector2(30, -4), Vector2(30, -4), Vector2(25, 0),
	Vector2(23, 8), Vector2(29, 4), Vector2(17, -3), Vector2(23, -4)
])
var _thorns_strip := PackedVector2Array([
	Vector2(-15, -4), Vector2(-7, -3), Vector2(14, -4), Vector2(12, -1),
	Vector2(16, 3), Vector2(5, 4), Vector2(-15, 3), Vector2(-13, 0)
])
var _thorns_lacquer := PackedColorArray([
	Color("ff401a"), Color("ffac53"), Color("ff492c"), Color("ff271d"),
	Color("eb1024"), Color("c20a21"), Color("ee1b1d"), Color("ff712c")
])
var _thorns_stroke := PackedVector2Array([
	Vector2(-12, -1.8), Vector2(11, -1.2), Vector2(13, 1.4),
	Vector2(-3, 2.1), Vector2(-11, 1.2), Vector2(-9.5, 0)
])
var _lantern_silk := PackedVector2Array([
	Vector2(-15, -14), Vector2(15, -14), Vector2(20, -5), Vector2(20, 7),
	Vector2(14, 16), Vector2(0, 18), Vector2(-14, 16), Vector2(-20, 7), Vector2(-20, -5)
])
var _lantern_dyed := PackedColorArray([
	Color("0d2755"), Color("081943"), Color("1576ab"), Color("164c98"),
	Color("071e54"), Color("1273a7"), Color("062356"), Color("126ea8"), Color("249fce")
])
var _lantern_pane := PackedVector2Array([
	Vector2(-8, -12), Vector2(8, -12), Vector2(11, -4), Vector2(10, 9),
	Vector2(7, 16), Vector2(-7, 16), Vector2(-10, 9), Vector2(-11, -4)
])
var _lantern_light := PackedColorArray([
	Color("062960"), Color("061e4e"), Color("0c5698"), Color("1289b5"),
	Color("074584"), Color("115490"), Color("1e9cba"), Color("0c68a6")
])
var _lantern_ribs := PackedVector2Array([
	Vector2(-15, -12), Vector2(-20, -5), Vector2(-20, -5), Vector2(-20, 7),
	Vector2(-20, 7), Vector2(-14, 16), Vector2(15, -12), Vector2(20, -5),
	Vector2(20, -5), Vector2(20, 7), Vector2(20, 7), Vector2(14, 16),
	Vector2(-8, -12), Vector2(-11, -4), Vector2(-11, -4), Vector2(-10, 9),
	Vector2(-10, 9), Vector2(-7, 16), Vector2(8, -12), Vector2(11, -4),
	Vector2(11, -4), Vector2(10, 9), Vector2(10, 9), Vector2(7, 16)
])
var _lantern_fret := PackedVector2Array([
	Vector2(11, -4), Vector2(15, -4), Vector2(15, -1), Vector2(13.5, -1),
	Vector2(13.5, 2), Vector2(17, 2), Vector2(17, -5), Vector2(20, -5)
])
var _lantern_plinth := PackedVector2Array([
	Vector2(-17, 13), Vector2(0, 15), Vector2(17, 13), Vector2(13, 19),
	Vector2(6, 20), Vector2(4, 23), Vector2(-4, 23), Vector2(-6, 20), Vector2(-13, 19)
])
var _lantern_inlay := PackedVector2Array([
	Vector2(-17, 13), Vector2(0, 15), Vector2(17, 13), Vector2(13, 18),
	Vector2(0, 20), Vector2(-13, 18), Vector2(-17, 13)
])
var _canopy_roof := PackedVector2Array([
	Vector2(-26, -21), Vector2(-21, -17), Vector2(-13, -19), Vector2(-5, -25),
	Vector2(5, -25), Vector2(13, -19), Vector2(21, -17), Vector2(26, -21),
	Vector2(23, -13), Vector2(16, -10), Vector2(0, -12), Vector2(-16, -10), Vector2(-23, -13)
])
var _canopy_glaze := PackedColorArray([
	_GILT, Color("1385ae"), Color("0c486f"), Color("31ccda"),
	Color("1484ac"), Color("0a3157"), Color("0c6c8a"), _GILT,
	Color("122238"), Color("051730"), Color("0c3753"), Color("061a35"), Color("0f2a4a")
])
var _canopy_eaves := PackedVector2Array([
	Vector2(-26, -21), Vector2(-23, -14), Vector2(-17, -12), Vector2(0, -14),
	Vector2(17, -12), Vector2(23, -14), Vector2(26, -21)
])
var _canopy_tiles := PackedVector2Array([
	Vector2(-22, -17), Vector2(-13, -19), Vector2(-13, -19), Vector2(-5, -25),
	Vector2(-4, -24), Vector2(-10, -16), Vector2(4, -24), Vector2(10, -16),
	Vector2(5, -25), Vector2(13, -19), Vector2(13, -19), Vector2(22, -17)
])
var _flame_fire := PackedVector2Array([
	Vector2(0, -11), Vector2(5, -5), Vector2(4, -1), Vector2(7, -4), Vector2(7.5, 2),
	Vector2(5, 7), Vector2(0, 9), Vector2(-5, 7), Vector2(-7, 3), Vector2(-7, -2),
	Vector2(-5, 0), Vector2(-4, -5)
])
var _flame_core := PackedVector2Array([
	Vector2(0, -5), Vector2(2, -1), Vector2(4, 3), Vector2(3, 6),
	Vector2(0, 8), Vector2(-3, 6), Vector2(-4, 3), Vector2(-2, 0)
])
var _arch_key := PackedVector2Array([
	Vector2(42, -14), Vector2(44, -8), Vector2(45.5, -7),
	Vector2(46, -3), Vector2(43, -3), Vector2(43, 3),
	Vector2(46, 3), Vector2(45.5, 7), Vector2(44, 8), Vector2(42, 14)
])
var _arch_joints := PackedVector2Array([
	Vector2(38, -16), Vector2(45, -19), Vector2(38, 16), Vector2(45, 19)
])
var _doors_planks := PackedVector2Array([
	Vector2(-30, -25), Vector2(-30, 25), Vector2(-20, -34), Vector2(-20, 34),
	Vector2(-10, -38), Vector2(-10, 38), Vector2(10, -38), Vector2(10, 38),
	Vector2(20, -34), Vector2(20, 34), Vector2(30, -25), Vector2(30, 25)
])
var _doors_hinges := PackedVector2Array([
	Vector2(-32, -21), Vector2(-14, -21), Vector2(14, -21), Vector2(32, -21),
	Vector2(-32, 21), Vector2(-14, 21), Vector2(14, 21), Vector2(32, 21)
])
var _doors_bolt := PackedVector2Array([
	Vector2(-35, -3), Vector2(-31, -7), Vector2(31, -7), Vector2(35, -3),
	Vector2(31, 1), Vector2(-31, 1)
])
var _doors_bronze := PackedColorArray([
	Color("60412d"), Color("c69352"), Color("92714d"),
	Color("614437"), Color("30212b"), Color("5c3c2d")
])
var _doors_lock := PackedVector2Array([
	Vector2(-11, -1), Vector2(11, -1), Vector2(11, 9), Vector2(7, 14),
	Vector2(0, 17), Vector2(-7, 14), Vector2(-11, 9)
])
var _doors_metal := PackedColorArray([
	Color("e1b268"), Color("b38a4e"), Color("684234"), Color("6a4a35"),
	Color("be8943"), Color("815033"), Color("a07b4c")
])
var _moonlight_peaks := PackedVector2Array([
	Vector2(-40, 1), Vector2(-35, -5), Vector2(-31, -8), Vector2(-26, -1),
	Vector2(-20, 3), Vector2(-17, 1), Vector2(-9, 9), Vector2(-7, 8), Vector2(0, 13),
	Vector2(9, 5), Vector2(14, 7), Vector2(20, 0), Vector2(24, 2), Vector2(31, -5),
	Vector2(34, -3), Vector2(40, -9), Vector2(39, 9), Vector2(36, 17), Vector2(-36, 17)
])
var _moonlight_shores := PackedVector2Array([
	Vector2(-39, 5), Vector2(-32, 1), Vector2(-28, 7), Vector2(-24, 5),
	Vector2(-15, 13), Vector2(-7, 16), Vector2(-35, 18)
])
var _moonlight_water := PackedVector2Array([
	Vector2(-37, 15), Vector2(37, 15), Vector2(31, 25), Vector2(24, 32),
	Vector2(13, 38), Vector2(0, 40), Vector2(-13, 38), Vector2(-24, 32), Vector2(-31, 25)
])
var _moonlight_depth := PackedColorArray([
	Color("71d6bf"), Color("8eeacf"), Color("47bcb6"), Color("269a9c"),
	Color("19848d"), Color("0e717f"), Color("147184"), Color("1e9398"), Color("45afab")
])
var _moonlight_snow := PackedVector2Array([
	Vector2(-31, -8), Vector2(-26, -1), Vector2(-26, -1), Vector2(-20, 3),
	Vector2(20, 0), Vector2(14, 7), Vector2(31, -5), Vector2(24, 2)
])
var _moonlight_reflection := PackedVector2Array([
	Vector2(-18, 16), Vector2(17, 16), Vector2(-10, 19), Vector2(6, 19),
	Vector2(-4, 22), Vector2(12, 22), Vector2(-8, 25), Vector2(4, 25),
	Vector2(-3, 28), Vector2(3, 28), Vector2(0, 31), Vector2(4, 31)
])
var _cloud_curl := PackedVector2Array([
	Vector2(28, -2), Vector2(18, -1), Vector2(8, -2), Vector2(5, -7),
	Vector2(1, -9), Vector2(-4, -9), Vector2(-9, -6), Vector2(-11, -2),
	Vector2(-10, 1), Vector2(-6, 3), Vector2(-2, 3), Vector2(1, 1),
	Vector2(1, -2), Vector2(-2, -4), Vector2(-5, -3), Vector2(-5, -1)
])
var _cloud_tail := PackedVector2Array([
	Vector2(-25, 4), Vector2(-21, 2), Vector2(-19, -2), Vector2(-16, -4),
	Vector2(-13, -3), Vector2(-12, 2), Vector2(-8, 5), Vector2(2, 6),
	Vector2(14, 4), Vector2(20, 5)
])
var _cloud_wisp := PackedVector2Array([
	Vector2(-16, 9), Vector2(-2, 9), Vector2(10, 7), Vector2(16, 7)
])

func paint(c: CanvasItem, kind: String, p: Vector2, t: float, focus: bool) -> void:
	var pulse: float = 0.5 + 0.5 * sin(t * 2.7)
	var gain: float = 0.74 + 0.18 * pulse + (0.45 if focus else 0.0)
	var radius: float = 34.0
	match kind:
		"gold":
			_backlight(c, p, radius, Color("ff9e26"), gain)
			_stone(c, p + Vector2(0, 1.3 * sin(t * 1.9)), t, pulse)
		"red":
			_backlight(c, p, radius, Color("ff202a"), gain)
			_thorns(c, p, t, pulse)
		"blue":
			_backlight(c, p, radius, Color("12ceff"), gain)
			_lantern(c, p + Vector2(0, 1.2 * sin(t * 2.1)), t, pulse)
		"gate", "open":
			radius = 51.0
			var opened: bool = kind == "open"
			_backlight(c, p, radius, _JADE if opened else Color("344660"), gain)
			_moon_gate(c, p, t, opened, pulse)
		_:
			return
	if focus:
		_sight(c, p, radius, t)

static func _make_wash() -> GradientTexture2D:
	var ramp: Gradient = Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.27, 0.52, 0.76, 1.0])
	ramp.colors = PackedColorArray([
		Color.WHITE, Color("ffffffe8"), Color("ffffff9d"), Color("ffffff30"), Color("ffffff00")
	])
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.width = 160
	texture.height = 160
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1, 0.5)
	texture.gradient = ramp
	return texture

func _mist(c: CanvasItem, center: Vector2, radii: Vector2, tint: Color) -> void:
	c.draw_texture_rect(_wash, Rect2(center - radii, radii * 2.0), false, tint)

func _backlight(c: CanvasItem, center: Vector2, radius: float, tint: Color, gain: float) -> void:
	_mist(c, center + Vector2(0, 3), Vector2(1.64, 1.58) * radius, Color("010619fa"))
	_mist(c, center, Vector2.ONE * radius * 1.36, Color(tint, 0.55 * gain))

func _spark(c: CanvasItem, center: Vector2, size: float, tint: Color) -> void:
	var frame: Transform2D = Transform2D(Vector2(size, 0), Vector2(0, size), center)
	_mist(c, center, Vector2.ONE * size * 2.1, Color(tint, 0.48))
	c.draw_colored_polygon(frame * _star, tint)

func _sight(c: CanvasItem, center: Vector2, radius: float, time: float) -> void:
	var distance: float = radius + 6.0 + 1.4 * cos(time * 6.0)
	for index in 4:
		var angle: float = PI * 0.25 + index * PI * 0.5 + 0.075 * sin(time * 3.0)
		var tip: Vector2 = center + Vector2.from_angle(angle) * distance
		var notch: PackedVector2Array = Transform2D(angle, tip) * _sight_points
		c.draw_arc(center, distance, angle - 0.32, angle + 0.32, 12, _INK, 4.4, true)
		c.draw_arc(center, distance, angle - 0.32, angle + 0.32, 12, _GILT, 2.1, true)
		c.draw_polyline(notch, _INK, 4.4, true)
		c.draw_polyline(notch, Color.WHITE, 2.2, true)

func _stone(c: CanvasItem, center: Vector2, time: float, pulse: float) -> void:

	var frame: Transform2D = Transform2D(0.0, center)
	c.draw_colored_polygon(frame * _stone_rock, Color("151427"))
	c.draw_polygon(frame * _stone_crown, _stone_crown_colors)
	c.draw_polygon(frame * _stone_ridge, _stone_ridge_colors)
	c.draw_polygon(frame * _stone_west, _stone_west_colors)
	c.draw_polygon(frame * _stone_east, _stone_east_colors)
	c.draw_polygon(frame * _stone_heel, _stone_heel_colors)
	c.draw_polygon(frame * _stone_face, _stone_face_colors)
	c.draw_multiline(frame * _stone_cuts, Color("ffdb8bdf"), 1.15)
	c.draw_multiline(frame * _stone_forks, Color("ffa729"), 1.3)
	_fissure(c, frame * _stone_left_crack, pulse)
	_fissure(c, frame * _stone_right_crack, 1.0 - pulse)
	_mist(c, center, Vector2(17, 17), Color("ff9e213c"))
	c.draw_circle(center + Vector2(0, -10), 2.0, _GILT, true, -1.0, true)
	c.draw_polyline(frame * _stone_crest, Color("9c4716"), 3.8, true)
	c.draw_polyline(frame * _stone_crest, _IVORY, 2.0, true)
	c.draw_polyline(frame * _stone_scroll, _GILT, 1.65, true)
	_spark(c, center + Vector2(-12, -13), 2.2 + pulse * 2.1, _IVORY)
	_spark(c, center + Vector2(7, 14), 3.8 - pulse * 1.8, _GILT)
	var drift: float = sin(time * 2.2)
	_chip(c, center + Vector2(-26, -18 + 2 * drift), -0.4 + drift * 0.13, 0.83)
	_chip(c, center + Vector2(21, -23 - drift), 0.6 - drift * 0.18, 0.7)
	_chip(c, center + Vector2(26, 15 - 2 * drift), 1.2 + drift * 0.16, 1.0)
	_chip(c, center + Vector2(-19, 23 + drift), -0.8 - drift * 0.16, 0.67)

func _fissure(c: CanvasItem, points: PackedVector2Array, pulse: float) -> void:
	c.draw_polyline(points, Color("ff720043"), 5.2 + pulse, true)
	c.draw_polyline(points, Color("ff9c14"), 2.65, true)
	c.draw_polyline(points, _IVORY, 1.0 + 0.5 * pulse, true)

func _chip(c: CanvasItem, center: Vector2, angle: float, size: float) -> void:

	var frame: Transform2D = Transform2D(angle, Vector2.ONE * size, 0.0, center)
	c.draw_polygon(frame * _chip_flake, _chip_shades)
	c.draw_polygon(frame * _chip_edge, _chip_light)

func _thorns(c: CanvasItem, center: Vector2, time: float, pulse: float) -> void:

	var turn: float = time * 0.54 + 0.1 * sin(time * 2.1)
	_mist(c, center, Vector2(39, 39), Color("ff150063"))
	for index in 6:
		var arm: Transform2D = Transform2D(turn + index * TAU / 6.0, center)
		c.draw_polygon(arm * _thorns_thorn, _thorns_blood)
		c.draw_colored_polygon(arm * _thorns_barb, Color("210b20"))
		c.draw_multiline(arm * _thorns_scars, Color("ffae68"), 1.2)
	c.draw_circle(center, 20.0, Color("310720"), true, -1.0, true)
	c.draw_circle(center, 18.4, Color("f03729"), false, 2.5, true)
	c.draw_circle(center, 16.2, Color("100b1c"), true, -1.0, true)
	_mist(c, center, Vector2(20, 20), Color("d609154b"))
	for index in 3:
		var edge: float = index * TAU / 3.0 - turn
		c.draw_arc(center, 18.8, edge, edge + 0.68, 10, Color("ffda8d"), 1.65, true)
		c.draw_arc(center, 15.0, edge + 0.8, edge + 1.8, 10, Color("b6222d"), 1.1, true)
	for index in 2:
		var angle: float = -PI * 0.25 if index == 0 else PI * 0.25
		var band: Transform2D = Transform2D(angle, center)
		c.draw_polygon(band * _thorns_strip, _thorns_lacquer)
		c.draw_colored_polygon(band * _thorns_stroke, Color("fff4c9"))
	_mist(c, center, Vector2.ONE * (8.0 + 3.0 * pulse), Color("ffdf9b91"))
	_spark(c, center, 2.4 + 1.2 * pulse, Color.WHITE)

func _lantern(c: CanvasItem, center: Vector2, time: float, pulse: float) -> void:

	var frame: Transform2D = Transform2D(0.0, center)
	var sway: float = sin(time * 2.15)
	_tassel(c, center + Vector2(-23, -13), 20.0, -2.0 + 1.7 * sway, 0.75)
	_tassel(c, center + Vector2(23, -13), 20.0, 2.0 + 1.7 * sway, 0.75)
	_tassel(c, center + Vector2(0, 21), 4.0, 3.2 * sin(time * 2.15 - 0.6), 1.08)
	c.draw_polygon(frame * _lantern_silk, _lantern_dyed)
	c.draw_polygon(frame * _lantern_pane, _lantern_light)
	_mist(c, center + Vector2(0, 3), Vector2(23, 17), Color("00f7ffb3"))
	for index in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var fretwork: Transform2D = Transform2D(Vector2(side, 0), Vector2.DOWN, center)
		c.draw_polyline(fretwork * _lantern_fret, Color("81fdf7"), 1.15, true)
		c.draw_line(center + Vector2(11 * side, 9), center + Vector2(20 * side, 7), _JADE, 1.15, true)
	var rails: PackedVector2Array = frame * _lantern_ribs
	c.draw_multiline(rails, Color("061c36"), 2.9)
	c.draw_multiline(rails, Color("d4bf79"), 1.0)
	c.draw_colored_polygon(frame * _lantern_plinth, Color("0b2245"))
	c.draw_polyline(frame * _lantern_inlay, Color("e5ba62"), 1.6, true)
	c.draw_line(center + Vector2(-5, 20), center + Vector2(5, 20), _ICE, 2.2, true)
	_canopy(c, center)
	_flame(c, center + Vector2(0, 2), time, pulse)

func _canopy(c: CanvasItem, center: Vector2) -> void:

	var frame: Transform2D = Transform2D(0.0, center)
	var handle: Vector2 = center + Vector2(0, -29)
	c.draw_circle(handle, 4.3, _INK, false, 3.6, true)
	c.draw_circle(handle, 4.3, _GILT, false, 1.8, true)
	c.draw_arc(handle, 4.3, PI, 1.61 * PI, 8, _IVORY, 1.6, true)
	c.draw_polygon(frame * _canopy_roof, _canopy_glaze)
	c.draw_multiline(frame * _canopy_tiles, Color("77e6ed"), 1.3)
	c.draw_polyline(frame * _canopy_eaves, Color("542f29"), 3.8, true)
	c.draw_polyline(frame * _canopy_eaves, _GILT, 1.65, true)
	c.draw_line(center + Vector2(-6, -25), center + Vector2(6, -25), _GILT, 2.6, true)
	_spark(c, center + Vector2(0, -18), 3.0, _ICE)

func _tassel(c: CanvasItem, top: Vector2, length: float, wind: float, size: float) -> void:
	var knot: Vector2 = top + Vector2(0.45 * wind, length)
	var end: Vector2 = knot + Vector2(wind, 10.0 * size)
	c.draw_line(top, knot, _GILT, 1.3, true)
	c.draw_line(knot, end, Color("08375c"), size * 5.0, true)
	c.draw_line(knot, end, Color("15d6ed"), size * 3.2, true)
	c.draw_line(knot, end + Vector2(2.8, -1) * size, Color("41c9e1"), 1.15, true)
	c.draw_line(knot, end + Vector2(-1, 1.4), _ICE, 1.05, true)
	c.draw_circle(knot, size * 3.4, Color("81532d"), true, -1.0, true)
	c.draw_circle(knot, size * 2.45, _GILT, true, -1.0, true)
	c.draw_circle(knot + Vector2(-0.65, -0.75), 1.1, _IVORY, true, -1.0, true)

func _flame(c: CanvasItem, center: Vector2, time: float, pulse: float) -> void:

	var frame: Transform2D = Transform2D(0.0, center)
	var tongue: PackedVector2Array = frame * _flame_fire
	tongue[0] += Vector2(2.4 * sin(4.7 * time), -1.4 * pulse)
	tongue[1].x += 0.9 * sin(5.2 * time)
	_mist(c, center, Vector2(13, 17), Color("61ffffb0"))
	c.draw_colored_polygon(tongue, Color("a8ffff"))
	c.draw_colored_polygon(frame * _flame_core, _IVORY)
	_spark(c, center + Vector2(0, 3), 2.5 + pulse, Color.WHITE)

func _moon_gate(c: CanvasItem, center: Vector2, time: float, opened: bool, pulse: float) -> void:
	_mist(c, center + Vector2(0, 47), Vector2(49, 10), Color("01071bdb"))
	if opened:
		_ripples(c, center, time)
	c.draw_circle(center, 51.5, _INK, true, -1.0, true)
	if opened:
		_moonlight(c, center, time, pulse)
	else:
		_doors(c, center, pulse)
	_arch(c, center, opened)
	if opened:
		var drift: float = 2.3 * sin(time * 1.2)
		_cloud(c, center + Vector2(-35 + drift, 24), 1.0)
		_cloud(c, center + Vector2(37 - drift, -17), -0.85)
		_spark(c, center + Vector2(-31, -33), 3.5 + pulse * 2.0, _IVORY)
		_spark(c, center + Vector2(28, 35), 5.0 - pulse * 2.0, _ICE)

func _arch(c: CanvasItem, center: Vector2, opened: bool) -> void:

	var rim: Color = Color("4bceb9") if opened else Color("354059")
	var shade: Color = Color("147578") if opened else Color("151c32")
	var glint: Color = _IVORY if opened else Color("a88a58")
	var relief: Color = Color("caffea") if opened else Color("68778c")
	c.draw_circle(center, 45.0, shade, false, 10.4, true)
	c.draw_arc(center, 45.0, 2.65, 6.22, 48, rim, 10.0, true)
	c.draw_circle(center, 49.0, glint, false, 1.5, true)
	c.draw_arc(center, 50.3, 3.52, 5.06, 24, relief, 1.2, true)
	c.draw_circle(center, 40.6, shade, false, 2.9, true)
	c.draw_circle(center, 40.4, glint, false, 1.45, true)
	for index in 8:
		var block: Transform2D = Transform2D(index * PI * 0.25, center)
		c.draw_polyline(block * _arch_key, relief, 1.45, true)
		c.draw_multiline(block * _arch_joints, shade, 1.6)
	c.draw_arc(center, 39.3, 0.48, 2.56, 32, relief, 1.45, true)
	if opened:
		c.draw_circle(center, 38.6, Color("e7fff9bb"), false, 2.2, true)
		_spark(c, center + Vector2(0, -45), 5.0, _IVORY)

func _doors(c: CanvasItem, center: Vector2, pulse: float) -> void:

	var frame: Transform2D = Transform2D(0.0, center)
	var seam: Vector2 = Vector2(0, 39.5)
	c.draw_circle(center + Vector2(0, 2), 38.8, Color("1d263e"), true, -1.0, true)
	_mist(c, center + Vector2(-9, 5), Vector2(34, 36), Color("44496791"))
	c.draw_multiline(Transform2D(0.0, center + Vector2.RIGHT) * _doors_planks, Color("41506a"), 1.3)
	c.draw_multiline(frame * _doors_planks, Color("11172b"), 1.6)
	c.draw_line(center - seam, center + seam, _INK, 5.5)
	c.draw_line(center - seam, center + seam, Color("95643e"), 1.1)
	c.draw_multiline(frame * _doors_hinges, _INK, 5.0)
	c.draw_multiline(frame * _doors_hinges, Color("5c5146"), 1.8)
	c.draw_arc(center, 36, 2.71, 5.87, 42, Color("02091f80"), 7.5, true)
	c.draw_colored_polygon(Transform2D(0.0, center + Vector2(0, 4)) * _doors_bolt, Color("020516c9"))
	c.draw_polygon(frame * _doors_bolt, _doors_bronze)
	c.draw_line(center + Vector2(-30, -6), center + Vector2(30, -6), Color("e5b577"), 1.2, true)
	for index in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var lug: Vector2 = center + Vector2(22 * side, -3)
		c.draw_rect(Rect2(lug - Vector2(4, 9), Vector2(8, 18)), _INK)
		c.draw_rect(Rect2(lug - Vector2(3, 8), Vector2(6, 16)), Color("74604b"))
		c.draw_line(lug + Vector2(-2, -7), lug + Vector2(-2, 7), Color("c1935d"), 1.2)
		c.draw_circle(lug, 1.65, Color("ffdb91"), true, -1.0, true)
	var shackle: Vector2 = center + Vector2(0, -4)
	c.draw_arc(shackle, 7.5, PI - 0.5, TAU + 0.5, 20, _INK, 6.8, true)
	c.draw_arc(shackle, 7.5, PI - 0.5, TAU + 0.5, 20, Color("dbab64"), 3.2, true)
	c.draw_colored_polygon(Transform2D(0.0, center + Vector2(0, 3)) * _doors_lock, _INK)
	c.draw_polygon(frame * _doors_lock, _doors_metal)
	c.draw_line(center + Vector2(-10, -1), center + Vector2(10, -1), Color("ffdc93"), 1.6)
	var hole: Vector2 = center + Vector2(0, 5)
	c.draw_circle(hole, 3.45, _INK, true, -1.0, true)
	c.draw_line(hole, hole + Vector2(0, 6.5), _INK, 3.1, true)
	_mist(c, hole, Vector2(5, 5), Color(1.0, 0.58, 0.17, 0.16 + pulse * 0.56))

func _ripples(c: CanvasItem, center: Vector2, time: float) -> void:
	var cycle: float = time * 0.44
	for index in 2:
		var phase: float = fposmod(cycle + 0.5 * index, 1.0)
		var radius: float = 51.0 + 13.0 * phase
		var fade: float = (1.0 - phase) * 0.78
		var start: float = 0.34 * time + PI * index
		c.draw_arc(center, radius, start, start + PI * 1.23, 48, Color(_IVORY, fade), 1.65, true)
		c.draw_arc(center, radius, start + PI * 1.34, start + TAU - 0.21, 24,
				Color(_ICE, fade), 1.2, true)

func _moonlight(c: CanvasItem, center: Vector2, time: float, pulse: float) -> void:

	var frame: Transform2D = Transform2D(0.0, center)
	var moon: Vector2 = center + Vector2(0, -6)
	c.draw_circle(center, 40.5, Color("278f97"), true, -1.0, true)
	_mist(c, moon, Vector2(45, 45), _JADE)
	_mist(c, moon, Vector2(34, 34), Color("fffabcdf"))
	c.draw_circle(moon, 21.0, Color("fffbdc"), true, -1.0, true)
	c.draw_arc(moon, 22.8, 3.25, 5.55, 32, Color("ffffe9d9"), 1.2, true)
	c.draw_colored_polygon(frame * _moonlight_peaks, Color("50b7a8"))
	c.draw_multiline(frame * _moonlight_snow, Color("cdfcde"), 1.2)
	c.draw_polygon(frame * _moonlight_water, _moonlight_depth)
	c.draw_colored_polygon(frame * _moonlight_shores, Color("1c8386"))
	var right: Transform2D = Transform2D(Vector2(-1, 0), Vector2.DOWN, center)
	c.draw_colored_polygon(right * _moonlight_shores, Color("269f97"))
	_mist(c, center + Vector2(0, 15), Vector2(30, 10), Color("fffed8d8"))
	var flicker: float = 0.9 * sin(time * 2.0)
	var waterline: Transform2D = Transform2D(0.0, center + Vector2(flicker, 0))
	c.draw_multiline(waterline * _moonlight_reflection, Color(_IVORY, 0.72 + pulse * 0.26), 1.5)
	_spark(c, center + Vector2(-24, -16), 2.0 + pulse, Color.WHITE)
	_spark(c, center + Vector2(17, -25), 3.0 - pulse, _IVORY)

func _cloud(c: CanvasItem, center: Vector2, size: float) -> void:

	var frame: Transform2D = Transform2D(Vector2(size, 0), Vector2(0, absf(size)), center)
	var curl: PackedVector2Array = frame * _cloud_curl
	var tail: PackedVector2Array = frame * _cloud_tail
	c.draw_polyline(curl, Color("0d6269ba"), 4.2, true)
	c.draw_polyline(tail, Color("0d6269ba"), 3.8, true)
	c.draw_polyline(curl, _IVORY, 2.35, true)
	c.draw_polyline(tail, _ICE, 1.9, true)
	c.draw_polyline(frame * _cloud_wisp, _GILT, 1.15, true)
