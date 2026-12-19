extends RefCounted

const INK := Color("091321")
const DEEP := Color("102437")
const ROCK := Color("1c4050")
const JADE := Color("306575")
const SLATE := Color("4c8792")
const RIM := Color("9be4dc")
const BRONZE := Color("6c3922")
const COPPER := Color("b66d31")
const GOLD := Color("f3b653")
const GILT := Color("ffe5a0")
const WHITE := Color("fffbd6")
const MINT := Color("68fff0")
const FIRE := Color("ff482e")

var beat := ""
var beat_age := 0.0
var show_fx := true
var floor_y := 552.0
var hoof_y := 0.0
var head_delta := Vector2.ZERO
var _stamp := 0.0
var _rear := 0.0
var _slam := 0.0
var _spread := 0.0
var _recoil := 0.0
var _canvas: CanvasItem
var _center: Vector2
var _at: Vector2
var _time: float
var _power: float
var _flash: float
var _death: float
var _opacity: float
var _breath: float
var _angry: bool
var _light: Color
var _seam: Color
var _uv := PackedVector2Array()


func paint(c: CanvasItem, p: Vector2, t: float, phase: int, charge: float, hurt: float, defeat: float) -> void:
	if defeat >= 1.0:
		return
	_canvas = c
	_center = p
	_time = t
	_power = clampf(charge, 0.0, 1.0)
	_flash = clampf(hurt, 0.0, 1.0)
	_death = clampf(defeat, 0.0, 1.0)
	_breath = sin(t * 2.35) * 2.7 + sin(t * 4.7) * 0.45
	_angry = phase >= 2
	_light = Color("ff743a") if _angry else MINT
	_seam = FIRE if _angry else Color("36bdc2")
	# 08 sends the two distinct attack beats into a single charge channel. Split them here.
	_recoil = sin(PI*_flash)
	if not show_fx: _flash = 0.0
	var tell := smoothstep(0.04,0.88,_power)
	_stamp = tell if beat=="tell_wave" else 0.0
	_rear = tell if beat=="tell_bolt" else 0.0
	_slam = 1.0-smoothstep(0.07,0.36,beat_age) if beat=="wave" else 0.0
	if beat=="bolt": _rear = 1.0-smoothstep(0.045,0.35,beat_age)
	_spread = smoothstep(0.0,0.85,beat_age) if beat=="rage" else (1.0 if _angry else 0.0)
	var heave := sin(PI*clampf(beat_age/1.40,0.0,1.0)) if beat=="rage" else 0.0
	var tuck := (1.0-smoothstep(0.83,1.0,_power))*_stamp
	hoof_y = floor_y-27.0*tuck
	var head := Vector2(13.0*_recoil-10.0*_stamp-12.0*_slam+9.0*_rear, _breath+29.0*_stamp+35.0*_slam-28.0*_rear-22.0*heave-8.0*_recoil)
	head_delta=head
	if show_fx: _stones()
	_mane(head)
	_leg()
	_trunk()
	_mantle()
	_bell()
	_part(head, Vector2(-24, -13), 0.06)
	_horn(Vector2(-105, -110), Vector2(-0.83, 0.88))
	_mask(head)
	_part(head, Vector2(21, -9), 0.12)
	_horn(Vector2(-34, -111), Vector2.ONE)
	_core()
	if _death > 0.0 and show_fx:
		_scatter()
	_canvas = null


func _part(offset: Vector2, flight: Vector2, delay: float) -> void:
	var split := smoothstep(delay, delay + 0.64, _death)
	_at = _center + offset + flight * split
	_opacity = 1.0 - smoothstep(delay + 0.12, delay + 0.66, _death)


func _tint(ink: Color) -> Color:
	var lit := ink.lerp(WHITE, _flash * 0.68)
	lit.a = ink.a * _opacity
	return lit


func _face(ink: Color, ax: float, ay: float, bx: float, by: float, cx: float, cy: float,
		dx: float = INF, dy: float = 0.0) -> void:
	var points := PackedVector2Array([_at + Vector2(ax, ay), _at + Vector2(bx, by), _at + Vector2(cx, cy)])
	if dx != INF:
		points.append(_at + Vector2(dx, dy))
	var colors := PackedColorArray()
	colors.resize(points.size())
	colors.fill(_tint(ink))
	sink.draw_primitive(points, colors, _uv)


func _strip(first: Vector2, second: Vector2, third: Vector2, fourth: Vector2,
		upper: Color, lower: Color) -> void:
	var high := _tint(upper)
	var low := _tint(lower)
	sink.draw_primitive(
		PackedVector2Array([_at + first, _at + second, _at + third, _at + fourth]),
		PackedColorArray([high, high, low, low]), _uv)


func _trace(ink: Color, width: float, path: Array[Vector2]) -> void:
	var points := PackedVector2Array()
	for point in path:
		points.append(_at + point)
	sink.draw_polyline(points, _tint(ink), width, true)


func _disc(pos: Vector2, radius: float, ink: Color) -> void:
	sink.draw_circle(_at + pos, radius, _tint(ink))


func _arc(pos: Vector2, radius: float, start: float, end: float, width: float, ink: Color) -> void:
	sink.draw_arc(_at + pos, radius, start, end, 32, _tint(ink), width, true)


func _lock(root: Vector2, tip: Vector2, depth: float, curl: float, crest: Color) -> void:
	var high := root
	var low := root + Vector2.DOWN * depth
	var wave := _time * 2.9 + root.y * 0.08
	for index in range(1, 10):
		var fraction := float(index) / 9.0
		var point := root.lerp(tip, fraction)
		point.y += sin(TAU * fraction) * curl
		point.y += sin(wave - 4.0 * fraction) * fraction * (4.0 + 3.0 * _power)
		var under := point + Vector2.DOWN * depth * (1.0 - fraction * fraction)
		if index == 9:
			_face(crest, high.x, high.y, point.x, point.y, low.x, low.y)
		else:
			_strip(high, point, under, low, crest, Color(DEEP, 0.62))
		high = point
		low = under


func _mane(head: Vector2) -> void:
	_part(head * 0.65, Vector2(21, -31), 0.0)
	_lock(Vector2(-81, -135), Vector2(6, -180), 39, -9, SLATE)
	_lock(Vector2(-45, -126), Vector2(94, -160), 50, -13, RIM)
	_lock(Vector2(9, -118), Vector2(145, -133), 45, -16, JADE)
	_lock(Vector2(21, -113), Vector2(123, -142), 30, -7, Color(RIM, 0.84))
	_lock(Vector2(64, -95), Vector2(164, -101), 37, -9, SLATE)
	_lock(Vector2(93, -41), Vector2(171, -57), 41, -8, RIM)
	_lock(Vector2(88, -16), Vector2(158, 22), 34, -7, JADE)
	_part(Vector2(0, -_breath), Vector2(27, 19), 0.04)
	_lock(Vector2(57, 32), Vector2(154, 45), 30, 10, SLATE)
	_lock(Vector2(50, 48), Vector2(130, 88), 27, 7, RIM)
	_lock(Vector2(33, 60), Vector2(103, 99), 24, 6, JADE)


func _leg() -> void:
	_part(Vector2(0,hoof_y-_center.y-151.0), Vector2(22, 10), 0.18)
	_face(INK, -6, 42, 97, 37, 66, 112, 13, 126)
	_face(INK, 14, 102, 65, 98, 78, 148, -32, 151)
	_face(INK, -32, 151, -27, 135, 15, 111)
	_face(ROCK, 18, 99, 49, 103, 42, 142, -24, 144)
	_face(JADE, -24, 144, -22, 136, 17, 116, 9, 137)
	_face(DEEP, 49, 103, 62, 107, 72, 143, 41, 142)
	_face(INK, 2, 148, 16, 125, 12, 149)
	_trace(RIM, 2.0, [Vector2(-24, 141), Vector2(-21, 135), Vector2(10, 117)])
	_trace(COPPER, 3.0, [Vector2(-24, 146), Vector2(0, 145)])
	_trace(COPPER, 3.0, [Vector2(15, 145), Vector2(52, 144), Vector2(70, 140)])
	_face(BRONZE, 4, 94, 73, 90, 68, 112, 12, 121)
	_face(GOLD, 4, 97, 33, 102, 31, 121, 10, 117)
	_face(COPPER, 33, 102, 72, 94, 67, 112, 31, 121)
	_trace(GILT, 2.2, [Vector2(8, 101), Vector2(32, 106), Vector2(69, 98)])
	_trace(BRONZE, 2.6, [Vector2(13, 108), Vector2(24, 111), Vector2(23, 115), Vector2(17, 113)])
	_trace(BRONZE, 2.6, [Vector2(58, 104), Vector2(42, 108), Vector2(41, 113), Vector2(49, 111)])
	_part(Vector2(-12*_stamp, _breath * 0.36-7*_stamp+6*_slam), Vector2(-17, 23), 0.09)
	_face(INK, -14, 58, 86, 49, 61, 94, 24, 106)
	_face(JADE, -10, 60, 27, 70, 23, 100, 3, 88)
	_face(ROCK, 27, 70, 79, 52, 58, 90, 23, 100)
	_face(SLATE, -8, 62, 24, 72, 7, 82)
	_trace(GOLD, 3.0, [Vector2(1, 85), Vector2(23, 100), Vector2(58, 89), Vector2(70, 70)])
	_trace(_light, 2.0, [Vector2(18, 79), Vector2(25, 90), Vector2(43, 79)])


func _trunk() -> void:
	_part(Vector2(0, _breath * 0.45), Vector2(5, 21), 0.23)
	_face(INK, -82, -85, 73, -116, 138, -32, -56, 26)
	_face(INK, -75, -49, 138, -34, 86, 66, -7, 81)
	_face(INK, -76, -51, -6, 76, -43, 55)
	_face(ROCK, -54, -38, 75, -69, 96, 34, 3, 66)
	_face(DEEP, -46, -33, 10, 28, -8, 67, -43, 49)
	_face(BRONZE, -62, -9, -3, 40, -5, 62, -58, 19)
	_trace(GOLD, 4.0, [Vector2(-57, 12), Vector2(-33, 38), Vector2(-5, 57), Vector2(59, 35)])
	_face(JADE, 2, 61, 72, 29, 48, 64, 7, 75)
	_face(ROCK, 48, 64, 72, 29, 99, 26, 80, 57)
	_trace(SLATE, 3.0, [Vector2(13, 68), Vector2(50, 55), Vector2(64, 44)])
	_trace(COPPER, 3.0, [Vector2(-30, 54), Vector2(1, 74), Vector2(51, 62), Vector2(74, 50)])
	_trace(_seam, 2.6, [Vector2(-28, 44), Vector2(3, 65), Vector2(28, 54)])


func _mantle() -> void:
	var lift := _breath - 6.0*_rear + 8.0*_stamp-13.0*_spread
	_part(Vector2(0, lift), Vector2(17, -36), 0.08)
	_face(INK, -12, -79, 27, -130, 54, -95, 39, -54)
	_face(SLATE, 0, -83, 27, -125, 29, -78)
	_face(ROCK, 27, -125, 51, -95, 29, -78)
	_face(INK, 20, -71, 83, -124, 122, -75, 76, -43)
	_face(JADE, 29, -76, 82, -119, 70, -80)
	_face(ROCK, 82, -119, 114, -78, 70, -80)
	_trace(RIM, 2.6, [Vector2(46, -91), Vector2(82, -119), Vector2(100, -98)])
	_trace(GOLD, 3.0, [Vector2(60, -94), Vector2(80, -108), Vector2(89, -94)])
	_part(Vector2(_power * 4.0+14.0*_spread, -lift * 0.5), Vector2(29, -9), 0.02)
	_face(INK, 69, -69, 150, -93, 145, -39, 106, -4)
	_face(JADE, 74, -69, 146, -88, 123, -53)
	_face(ROCK, 146, -88, 141, -44, 108, -19, 123, -53)
	_trace(RIM, 2.0, [Vector2(104, -76), Vector2(146, -88), Vector2(143, -66)])
	_trace(COPPER, 3.0, [Vector2(113, -65), Vector2(135, -77), Vector2(125, -55)])
	_face(INK, 102, -38, 158, -53, 145, -2, 103, 25)
	_face(SLATE, 103, -35, 154, -49, 131, -20)
	_face(ROCK, 154, -49, 141, -5, 101, 18, 131, -20)
	_trace(GILT, 2.0, [Vector2(123, -39), Vector2(154, -49), Vector2(148, -32)])
	_trace(_seam, 3.0, [Vector2(117, -15), Vector2(134, -22), Vector2(140, -34)])
	_part(Vector2(3.0 * _power, sin(_time * 2.35 - 1.1) * 3.0), Vector2(31, 23), 0.1)
	_face(INK, 64, 12, 144, -10, 115, 46, 56, 65)
	_face(ROCK, 69, 28, 137, -4, 111, 42, 60, 60)
	_face(JADE, 69, 28, 137, -4, 105, 28, 60, 60)
	_trace(GOLD, 3.0, [Vector2(65, 55), Vector2(109, 39), Vector2(130, 10)])
	_trace(_light, 2.0, [Vector2(84, 40), Vector2(102, 33), Vector2(110, 22)])
	_part(Vector2(_power * 3.0, lift * 0.8), Vector2(37, 4), 0.17)
	_face(INK, 5, -56, 70, -101, 128, -66, 99, -11)
	_face(INK, 5, -56, 128, -66, 99, 12, 49, 43)
	_face(BRONZE, 11, -55, 70, -95, 123, -64, 101, -20)
	_face(BRONZE, 11, -55, 122, -63, 95, 10, 50, 38)
	_face(SLATE, 15, -55, 70, -90, 71, -66, 37, -39)
	_face(JADE, 70, -90, 118, -62, 89, -43, 71, -66)
	_face(ROCK, 37, -39, 71, -66, 89, -43, 51, 32)
	_face(DEEP, 89, -43, 118, -62, 91, 6, 51, 32)
	_face(ROCK, 15, -55, 37, -39, 51, 32)
	_trace(GOLD, 3.4, [Vector2(24, -63), Vector2(70, -93), Vector2(120, -63), Vector2(97, -2)])
	_trace(GILT, 1.8, [Vector2(57, -83), Vector2(70, -93), Vector2(103, -73)])
	_trace(COPPER, 4.0, [Vector2(50, 34), Vector2(93, 8), Vector2(102, -12)])
	var fret: Array[Vector2] = [
		Vector2(42, -50), Vector2(70, -77), Vector2(106, -57),
		Vector2(87, -18), Vector2(59, -5), Vector2(48, -34),
		Vector2(69, -58), Vector2(88, -48), Vector2(77, -30), Vector2(65, -26),
		Vector2(64, -38), Vector2(71, -43)
	]
	_trace(DEEP, 8.0, fret)
	_trace(COPPER, 4.2, fret)
	_trace(GILT, 1.8, [Vector2(49, -58), Vector2(70, -77), Vector2(94, -64)])
	_trace(GOLD, 2.0, [Vector2(49, -35), Vector2(69, -58), Vector2(87, -48)])
	_face(_seam, 61, 13, 83, -5, 73, 9)
	_face(_light, 67, 5, 83, -5, 73, 4)
	if show_fx and (_angry or _power > 0.0 or _death > 0.0):
		var fissure := Color(_seam, maxf(_power, _death) if not _angry else 1.0)
		_trace(fissure, 3.0, [Vector2(35, -7), Vector2(51, -19), Vector2(44, -28),
				Vector2(71, -43), Vector2(96, -39), Vector2(112, -55)])
		_trace(fissure, 2.0, [Vector2(96, -39), Vector2(89, -32), Vector2(100, -26)])
		_trace(fissure, 2.4, [Vector2(71, -43), Vector2(81, -63), Vector2(75, -68), Vector2(85, -81)])
		_disc(Vector2(71, -43), 10.0, Color(fissure, fissure.a * 0.24))


func _hoop(pos: Vector2, radius: float) -> void:
	_arc(pos, radius, 0, TAU, 7.0, INK)
	_arc(pos, radius, 0, TAU, 4.5, COPPER)
	_arc(pos, radius, 0.35, 3.6, 3.0, GOLD)
	_arc(pos, radius, 1.9, 2.8, 1.8, WHITE)
	_arc(pos, radius, 4.2, 5.6, 1.8, GILT)


func _bell() -> void:
	var sway := sin(_time * 2.35 - 0.6)*(4.0+3.0*_power)-11.0*_slam+7.0*_rear
	_part(Vector2(0, _breath * 0.45), Vector2(-38, 29), 0.03)
	var hook := Vector2(-71.0 + sway, 39)
	_trace(INK, 7.0, [Vector2(-51, -8), Vector2(-64, 17), hook])
	_trace(GOLD, 3.4, [Vector2(-51, -8), Vector2(-64, 17), hook])
	_hoop(Vector2(-64, 18), 5.0)
	_hoop(hook, 6.0)
	_at += hook
	_face(Color("9f3024"), -4, 5, -7, 20, -37, 38, -21, 15)
	_face(Color("f15432"), -3, 7, -21, 15, -37, 38)
	_disc(Vector2(-sway * 0.5, 39), 5.5, BRONZE)
	_disc(Vector2(-sway * 0.5, 40), 3.5, GOLD)
	_face(INK, -9, 3, 10, 3, 21, 37, -22, 37)
	_face(COPPER, -7, 6, 7, 6, 16, 32, -17, 32)
	_face(GOLD, -7, 6, 1, 7, -1, 31, -16, 32)
	_face(BRONZE, 4, 8, 8, 7, 16, 32, 9, 30)
	_trace(GILT, 2.4, [Vector2(-15, 26), Vector2(-7, 7), Vector2(5, 7)])
	_trace(BRONZE, 2.4, [Vector2(-10, 16), Vector2(0, 25), Vector2(10, 16)])
	_face(ROCK, -4, 17, 0, 12, 4, 17, 0, 21)
	_face(GOLD, -18, 29, 17, 29, 19, 34, -20, 34)
	_trace(GILT, 1.5, [Vector2(-17, 31), Vector2(8, 31)])


func _horn(root: Vector2, scale: Vector2) -> void:
	_at += root
	var inner: Array[Vector2] = [
		Vector2(-12, -16), Vector2(8, -22), Vector2(24, -32), Vector2(35, -45),
		Vector2(40, -58), Vector2(39, -72), Vector2(34, -82)
	]
	var outer: Array[Vector2] = [
		Vector2(8, 18), Vector2(31, 7), Vector2(48, -10), Vector2(60, -31),
		Vector2(61, -55), Vector2(52, -73), Vector2(41, -86)
	]
	var flare := signf(scale.x)*(0.15*_spread+0.10*_rear)
	var lean := -0.34*_stamp-0.40*_slam+0.16*_rear+flare
	var tip := (Vector2(23,-96) * scale).rotated(lean)
	for index in range(inner.size()):
		inner[index] = (inner[index]*scale).rotated(lean)
		outer[index] = (outer[index]*scale).rotated(lean)
	for index in range(inner.size() - 1):
		var start := inner[index]
		var end := inner[index + 1]
		var foot := outer[index]
		var heel := outer[index + 1]
		var upper := GOLD if index == 0 or index >= 4 else SLATE
		var lower := COPPER if index == 0 or index >= 4 else ROCK
		var ridge := start.lerp(foot, 0.35)
		var next := end.lerp(heel, 0.35)
		_strip(start, end, next, ridge, upper, lower)
		_strip(ridge, next, heel, foot, lower, INK)
		_trace(GILT if index >= 4 else RIM, 1.5, [start, end])
		_trace(BRONZE if index >= 4 else INK, 3.3, [foot, heel])
		_trace(INK, 2.8, [start, ridge, foot])
		_trace(GOLD, 1.7, [start.lerp(end, 0.14), ridge.lerp(next, 0.14)])
		if index == 1 or index == 4:
			_strip(start, start.lerp(end, 0.3), foot.lerp(heel, 0.3), foot, GILT, COPPER)
			_trace(GOLD, 1.7, [foot, heel])
	_face(GOLD, inner[6].x, inner[6].y, tip.x, tip.y, outer[6].x, outer[6].y)
	_trace(GILT, 1.6, [inner[5], inner[6], tip])
	_trace(_light, 1.7 + _power, [inner[1], inner[2], inner[3], inner[4]])
	if show_fx and _power > 0.02:
		var flick := sin(_time * 34.0) * 3.0
		var fork: Array[Vector2] = [
			tip, (Vector2(24 + flick, -70) * scale).rotated(lean), (Vector2(16, -73) * scale).rotated(lean),
			(Vector2(23 - flick, -53) * scale).rotated(lean), (Vector2(11, -49) * scale).rotated(lean), inner[1]
		]
		_trace(Color(_seam, _power * 0.32), 6.0, fork)
		_trace(Color(_light, _power), 1.8, fork)


func _mask(head: Vector2) -> void:
	_part(head, Vector2(-26, -17), 0.15)
	_lock(Vector2(-72, -71), Vector2(42, -44), 41, -9, SLATE)
	_lock(Vector2(-65, -38), Vector2(12, 14), 25, 6, RIM)
	_lock(Vector2(-107, -31), Vector2(-50, 14), 24, 6, JADE)
	_face(INK, -164, -112, -117, -106, -103, -75, -140, -88)
	_face(JADE, -160, -109, -121, -102, -139, -92)
	_trace(RIM, 1.8, [Vector2(-161, -110), Vector2(-137, -105)])
	_face(INK, -134, -102, -85, -145, -26, -126, -14, -73)
	_face(INK, -134, -102, -14, -83, -46, -34, -114, -19)
	_face(ROCK, -131, -99, -83, -138, -29, -121, -41, -83)
	_face(JADE, -100, -121, -72, -151, -68, -121, -91, -95)
	_face(SLATE, -81, -133, -52, -144, -65, -107)
	_face(DEEP, -121, -89, -22, -83, -53, -40, -97, -30)
	_trace(RIM, 1.7, [Vector2(-110, -119), Vector2(-91, -136), Vector2(-84, -134), Vector2(-73, -149)])
	_face(INK, -38, -98, 42, -112, 17, -75, -21, -65)
	_face(JADE, -31, -95, 37, -109, 5, -87, -22, -80)
	_face(BRONZE, -23, -80, 32, -105, 13, -79, -14, -70)
	_trace(RIM, 2.0, [Vector2(6, -102), Vector2(38, -110), Vector2(28, -96)])
	_trace(GOLD, 2.6, [Vector2(-11, -75), Vector2(11, -81), Vector2(22, -94)])
	var jewel := Vector2(13.0 + sin(_time * 2.35) * 1.8, -67)
	_hoop(jewel, 11.0)
	_disc(jewel + Vector2(0, 12), 4.2, BRONZE)
	_disc(jewel + Vector2(0, 12), 2.6, _light)
	_face(INK, -86, -71, -19, -95, -31, -52, -75, -28)
	_face(COPPER, -73, -64, -23, -91, -37, -53, -69, -35)
	_face(GOLD, -74, -65, -25, -90, -43, -69, -70, -53)
	_face(ROCK, -66, -58, -34, -79, -41, -56, -64, -42)
	_trace(GILT, 2.1, [Vector2(-76, -63), Vector2(-45, -75), Vector2(-25, -90)])
	_trace(GOLD, 2.4, [Vector2(-63, -55), Vector2(-47, -67), Vector2(-48, -58), Vector2(-56, -53)])
	_face(BRONZE, -120, -106, -85, -132, -45, -117, -97, -81)
	_face(GOLD, -117, -106, -85, -129, -91, -111, -101, -89)
	_face(COPPER, -85, -129, -52, -117, -90, -96)
	_face(DEEP, -105, -106, -87, -123, -72, -115, -96, -95)
	_face(_seam, -99, -106, -86, -119, -82, -113, -96, -100)
	_trace(GILT, 1.7, [Vector2(-104, -108), Vector2(-86, -125), Vector2(-68, -115)])
	_face(INK, -136, -104, -100, -89, -94, -64, -125, -73)
	_face(INK, -95, -81, -34, -105, -50, -77, -86, -63)
	_face(COPPER, -137, -112, -103, -101, -97, -78, -128, -94)
	_face(GOLD, -137, -112, -104, -97, -100, -84)
	_face(COPPER, -100, -83, -69, -109, -24, -116, -54, -91)
	_face(GOLD, -97, -84, -69, -109, -29, -115, -62, -97)
	_trace(GILT, 2.5, [Vector2(-94, -84), Vector2(-69, -108), Vector2(-38, -113)])
	_trace(GILT, 1.8, [Vector2(-132, -109), Vector2(-107, -97), Vector2(-102, -87)])
	_eyes()
	_face(BRONZE, -105, -96, -87, -83, -88, -53, -121, -60)
	_face(GOLD, -105, -95, -97, -84, -110, -58, -121, -60)
	_face(COPPER, -97, -84, -83, -65, -88, -54, -110, -58)
	_trace(GILT, 2.4, [Vector2(-104, -92), Vector2(-100, -83), Vector2(-111, -61)])
	if _angry:
		_trace(FIRE, 3.0, [Vector2(-91, -94), Vector2(-67, -115), Vector2(-66, -123), Vector2(-51, -135)])
		_trace(FIRE, 3.0, [Vector2(-55, -79), Vector2(-60, -64), Vector2(-47, -66), Vector2(-53, -49)])
		_trace(GILT, 1.0, [Vector2(-60, -64), Vector2(-47, -66)])
	_snout(head)


func _eyes() -> void:
	var flare := 0.5 + 0.5 * sin(_time * 3.6)
	var slit := 2.0 * flare + 1.5 * _power
	var shine := Color("ffdd70") if _angry else Color("caffff")
	if show_fx: _disc(Vector2(-70, -80), 17.0 + 4.0 * _power, Color(_seam, 0.13 + flare * 0.1))
	if show_fx: _disc(Vector2(-115, -83), 12.0, Color(_seam, 0.15 + flare * 0.09))
	_face(_seam, -127, -93, -105, -81, -104, -72, -118, -76)
	_face(_light, -124, -89, -106, -80, -105, -75 + slit, -116, -78 + slit)
	_face(shine, -118, -85, -107, -80, -107, -76 + slit)
	_face(_seam, -88, -77, -45, -95, -57, -76, -80, -68)
	_face(_light, -86, -76, -49, -91, -62, -79 + slit, -81, -71 + slit)
	_face(shine, -83, -75, -61, -85, -70, -75 + slit, -79, -73 + slit)
	_face(INK, -75, -80, -72, -81, -75, -71 + slit)
	_disc(Vector2(-78, -75), 1.7, WHITE)


func _snout(head: Vector2) -> void:
	_part(head, Vector2(-35, 20), 0.13)
	_face(INK, -144, -41, -72, -60, -75, -24, -119, -14)
	_face(JADE, -136, -34, -78, -43, -81, -27, -117, -19)
	_trace(GOLD, 2.1, [Vector2(-114, -20), Vector2(-94, -24), Vector2(-78, -33)])
	_face(INK, -154, -51, -122, -67, -87, -61, -78, -40)
	_face(INK, -154, -51, -78, -44, -99, -29, -146, -31)
	_face(JADE, -150, -51, -121, -64, -91, -58, -82, -43)
	_face(ROCK, -150, -51, -82, -43, -102, -33, -144, -35)
	_face(SLATE, -149, -52, -123, -64, -96, -58, -125, -53)
	_trace(RIM, 1.8, [Vector2(-148, -52), Vector2(-123, -63), Vector2(-106, -61)])
	_face(INK, -146, -47, -140, -53, -133, -50, -136, -40)
	_face(INK, -118, -49, -103, -54, -96, -47, -114, -39)
	_trace(GOLD, 2.0, [Vector2(-119, -47), Vector2(-110, -54), Vector2(-101, -54), Vector2(-96, -48)])
	_trace(COPPER, 1.8, [Vector2(-146, -47), Vector2(-141, -54), Vector2(-135, -52)])
	_hoop(Vector2(-126, -30), 12.0)
	_face(ROCK, -133, -49, -120, -50, -122, -37, -130, -37)
	_trace(SLATE, 2.0, [Vector2(-132, -47), Vector2(-130, -39), Vector2(-123, -39)])


func _stones() -> void:
	_shard(Vector2(-166, 12), 7.0, 0.4)
	_shard(Vector2(-132, 53), 11.0, 2.1)
	_shard(Vector2(-98, 110), 6.0, 5.4)
	_shard(Vector2(-49, 93), 9.0, 3.6)
	_shard(Vector2(114, 117), 7.5, 1.7)
	_shard(Vector2(158, 75), 12.0, 4.2)
	_shard(Vector2(168, -4), 6.0, 0.9)


func _shard(anchor: Vector2, size: float, seed_angle: float) -> void:
	var wave := seed_angle + _time * 1.85
	var hover := Vector2(3.0 * cos(wave), 6.0 * sin(wave) - 14.0 * _power)
	_part(anchor + hover, Vector2(signf(anchor.x) * 16.0, -40), 0.0)
	var tilt := size * 0.38 * sin(wave * 0.7)
	_face(INK, -size, -size * 0.4, tilt, -size * 1.35, size, 0, -tilt, size * 1.25)
	_face(ROCK, -size, -size * 0.4, tilt, -size * 1.35, size * 0.12, 0, -tilt, size * 1.15)
	_face(JADE, tilt, -size * 1.35, size, 0, 0, 0)
	_trace(RIM, 1.5, [Vector2(-size, -size * 0.4), Vector2(tilt, -size * 1.35)])
	_trace(_light if _angry or _power > 0.4 else GOLD, 1.7, [Vector2(-size * 0.65, 0),
			Vector2(0, size * 0.2), Vector2(size * 0.63, -size * 0.23)])


func _core() -> void:
	_part(Vector2.ZERO, Vector2.ZERO, 0.33)
	var pulse := 0.5 + 0.5 * sin(_time * 3.8)
	var heat := _power + 0.12 * pulse
	var hub := Vector2.ZERO
	if show_fx: _disc(hub, 60.0 + heat * 13.0, Color(GOLD, 0.07 + heat * 0.07))
	if show_fx: _disc(hub, 51.0 + heat * 9.0, Color(GOLD, 0.13 + heat * 0.13))
	_disc(hub, 44.0, INK)
	for index in range(8):
		var angle := TAU * float(index) / 8.0 + PI / 8.0
		var axis := Vector2.from_angle(angle)
		var side := Vector2(-axis.y, axis.x)
		var end := axis * (51.0 + 4.0 * _power + float(index % 2) * 3.0)
		var left := axis * 40.0 - side * 9.0
		var right := axis * 40.0 + side * 9.0
		_strip(left, end, right, axis * 35.0, GOLD, BRONZE)
		_trace(GILT, 1.6, [left, end])
		_disc(axis * 43.0, 2.1, _light if _angry else BRONZE)
	_disc(hub, 40.5, COPPER)
	_disc(hub, 38.0, BRONZE)
	_arc(hub, 37.0, 0, TAU, 2.5, GILT)
	_disc(hub, 35.0, Color("ff8b16"))
	_disc(hub, 32.0, GOLD.lerp(GILT, heat * 0.65))
	for index in range(3):
		var angle := _time * 0.55 + _power * 1.8 + TAU * float(index) / 3.0
		var axis := Vector2.from_angle(angle)
		var side := Vector2(-axis.y, axis.x)
		_arc(hub, 29.0, angle, angle + 1.55, 3.2, WHITE)
		_strip(axis * 29.0, axis * 24.0 + side * 7.0, axis * 11.0 - side * 2.0,
				axis * 15.0 - side * 8.0, GILT, COPPER)
		_disc(axis * 28.0, 2.8, WHITE)
	_disc(hub, 20.0 + heat * 5.5, Color(WHITE, 0.45 + 0.38 * _power))
	_face(WHITE, -12, 0, 0, -23, 12, 0, 0, 23)
	_face(WHITE, -24, 0, 0, -7, 24, 0, 0, 7)
	_disc(hub, 9.0 + heat * 5.0, Color.WHITE)
	_disc(hub, 39.0 + heat * 8.0, Color(GILT, 0.1 + heat * 0.14))


func _scatter() -> void:
	_at = _center
	_opacity = smoothstep(0.0, 0.16, _death) * (1.0 - smoothstep(0.32, 0.72, _death))
	_trace(GILT, 2.4, [Vector2(-3, -6), Vector2(-42, -30), Vector2(-36, -44),
			Vector2(-78, -60), Vector2(-75, -75), Vector2(-98, -115)])
	_trace(WHITE, 2.1, [Vector2(0, 4), Vector2(27, 45), Vector2(17, 58),
			Vector2(42, 84), Vector2(33, 102), Vector2(45, 131)])
	_trace(GILT, 2.6, [Vector2(11, -6), Vector2(48, -17), Vector2(60, -38),
			Vector2(87, -33), Vector2(99, -52), Vector2(131, -63)])
	for index in range(42):
		var seed_angle := float(index) * 2.39996
		var progress := clampf((_death - 0.008 * float(index)) / 0.67, 0.0, 1.0)
		if progress <= 0.0 or progress >= 1.0:
			continue
		var radius := 0.23 + 0.72 * fposmod(float(index) * 0.618, 1.0)
		var axis := Vector2.from_angle(seed_angle)
		var pos := axis * Vector2(135, 118) * radius
		pos += Vector2(46.0 * axis.x, -68.0 + 21.0 * axis.y) * progress
		pos.y -= 16.0
		_opacity = sin(PI * progress)
		var size := (2.5 + float(index % 5)) * (1.0 - progress)
		var drift := Vector2.from_angle(seed_angle + _time * 2.0) * size
		var cross := Vector2(-drift.y, drift.x) * 0.58
		_strip(pos - cross, pos - drift, pos + cross, pos + drift, GILT, _seam)

var sink = preload("res://render_sink.gd").new()
