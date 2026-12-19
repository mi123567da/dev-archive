extends Node2D

const VALLEY: Texture2D = preload("res://assets/map/huashan/far-bg.png")
const PINES: Texture2D = preload("res://assets/map/huashan-hd/mountain-mid-bg.png")
const MIST: Texture2D = preload("res://assets/map/foothill-courtyard/silver-mist.png")
const TIMBER: Texture2D = preload("res://assets/map/west-forge/old-post.png")
const BANNER: Texture2D = preload("res://maps/trail_design/east_wind/pennant.png")
const LAMP: Texture2D = preload("res://assets/map/foothill-courtyard/stone-lamp.png")
const GRANITE: Texture2D = preload("res://assets/map/huashan/rock-material.png")
const LEDGE: Texture2D = preload("res://assets/map/huashan-hd/path-strip.png")
const FERN: Texture2D = preload("res://assets/map/foothill-courtyard/botanical/fern.png")

const FLOOR_Y: float = 590.0
const LEFT: float = 30.0
const RIGHT: float = 1250.0
const BLEED: float = 512.0
const WIDTH: float = 1280.0 + BLEED * 2.0
const INK: Color = Color("07131c")


func _ready() -> void:
	z_index = -64
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _draw() -> void:
	sink.draw_rect(Rect2(-3456, -3736, 8192, 8192), INK)
	_draw_valley()
	_draw_gate(0.0, 1.0, 318.0)
	_draw_gate(1280.0, -0.82, 300.0)
	_draw_cliffs()
	_draw_steps()
	_draw_frame()


func _wash(box: Rect2, first: Color, last: Color, horizontal: bool = false) -> void:
	var corners: PackedVector2Array = PackedVector2Array([
		box.position, Vector2(box.end.x, box.position.y),
		box.end, Vector2(box.position.x, box.end.y)
	])
	var colors: PackedColorArray = PackedColorArray([
		first, last if horizontal else first, last, first if horizontal else last
	])
	sink.draw_polygon(corners, colors)


func _draw_valley() -> void:
	sink.draw_texture_rect_region(VALLEY, Rect2(-330, 4, 1680, 595),
			Rect2(0, 0, 1536, 544), Color("ccdfd5"))
	sink.draw_texture_rect_region(PINES, Rect2(-186, 66, 1652, 528),
			Rect2(0, 160, 1536, 640), Color("8eb4ae"))
	sink.draw_texture_rect(MIST, Rect2(48, 382, 810, 128), false, Color("b7dcd7cb"))
	sink.draw_texture_rect(MIST, Rect2(538, 405, 665, 76), false, Color("f0ebd8bd"))
	_wash(Rect2(0, 0, 1280, 222), INK, Color("0a1b27cc"))
	_wash(Rect2(0, 222, 1280, 122), Color("0a1b27cc"), Color("0d2d3910"))
	_wash(Rect2(0, 344, 1280, 84), Color("0d2d3910"), Color("15323d2b"))
	_wash(Rect2(0, 428, 1280, 101), Color("15323d2b"), Color("112536b8"))
	_wash(Rect2(0, 529, 1280, 61), Color("112536b8"), Color("0c1e2be7"))


func _draw_gate(origin: float, facing: float, beam_y: float) -> void:
	sink.draw_set_transform(Vector2(origin, 0), 0.0, Vector2(facing, 1))
	sink.draw_rect(Rect2(-496, 0, 513, FLOOR_Y), INK)
	_wash(Rect2(-460, beam_y, 470, 208), Color("221e22"), Color("0f1c24"))
	var lattice: PackedVector2Array = PackedVector2Array()
	for bay in 5:
		var left: float = -410.0 + 82.0 * bay
		_wash(Rect2(left, beam_y + 51, 62, 103), Color("372d2b"), Color("704632"))
		for bar in 6:
			var upright: float = left + 5.5 + bar * 10
			lattice.append(Vector2(upright, beam_y + 51))
			lattice.append(Vector2(upright, beam_y + 154))
		lattice.append(Vector2(left, beam_y + 69))
		lattice.append(Vector2(left + 62, beam_y + 69))
		lattice.append(Vector2(left, beam_y + 132))
		lattice.append(Vector2(left + 62, beam_y + 132))
	sink.draw_multiline(lattice, Color("151d24"), 3.0)
	_draw_pillar(88, beam_y + 18, 519, 27)
	_draw_pillar(6, beam_y + 26, 580, 50)
	_draw_pillar(-206, beam_y + 26, 580, 50)
	sink.draw_set_transform(Vector2(origin, beam_y), 0.0, Vector2(facing, 1))
	_draw_eave()
	if facing > 0:
		sink.draw_line(Vector2(132, 17), Vector2(132, 38), Color("322831"), 3.0)
		sink.draw_line(Vector2(187, 10), Vector2(187, 38), Color("322831"), 3.0)
		sink.draw_texture_rect(BANNER, Rect2(108, 29, 159, 146), false, Color("9d9388"))
		_draw_bell(Vector2(299, -24), 38.0)
	else:
		_draw_bell(Vector2(297, -23), 44.0)
		sink.draw_line(Vector2(152, 8), Vector2(152, 37), Color("342a2b"), 3.0)
		sink.draw_line(Vector2(203, 3), Vector2(203, 37), Color("342a2b"), 3.0)
		sink.draw_set_transform(Vector2(origin + 226 * facing, beam_y), 0.0, Vector2(-facing, 1))
		sink.draw_texture_rect(BANNER, Rect2(0, 27, 144, 105), false, Color("877d72"))
	sink.draw_set_transform(Vector2.ZERO)


func _draw_pillar(center: float, top: float, foot: float, width: float) -> void:
	var left: float = center - width * 0.5
	sink.draw_texture_rect(TIMBER, Rect2(left, top, width, foot - top), false, Color("896763"))
	_wash(Rect2(left, top, width * 0.74, foot - top), Color("081621ed"), Color("42272830"), true)
	_wash(Rect2(left + width * 0.74, top, width * 0.26, foot - top),
			Color("42272830"), Color("1b1621ca"), true)
	sink.draw_rect(Rect2(left + width - 3, top, 1.5, foot - top), Color("bd8e5d82"))
	for tier in 3:
		var overhang: float = 24.0 - 8.0 * tier
		var bracket: Rect2 = Rect2(left - overhang, top + 10 * tier, width + 2 * overhang, 10)
		_wash(bracket, Color("51332e"), Color("151d23"))
		sink.draw_rect(Rect2(bracket.position, Vector2(bracket.size.x, 1.5)), Color("956b47"))
	sink.draw_rect(Rect2(left - 2, foot - 46, width + 4, 12), Color("1a2025"))
	sink.draw_rect(Rect2(left - 2, foot - 44, width + 4, 2), Color("745c44"))
	sink.draw_texture_rect(GRANITE, Rect2(left - 6, foot - 30, width + 12, 30), false, Color("708791"))
	sink.draw_rect(Rect2(left - 9, foot - 34, width + 18, 6), Color("364552"))
	sink.draw_rect(Rect2(left - 9, foot - 34, width + 18, 1.5), Color("758589"))


func _draw_eave() -> void:
	sink.draw_colored_polygon(PackedVector2Array([
		Vector2(-496, -24), Vector2(269, -40), Vector2(238, -8),
		Vector2(159, 14), Vector2(128, 31), Vector2(-496, 31)
	]), Color("101820"))
	_wash(Rect2(-496, 9, 646, 17), Color("201a1e"), Color("4b302b"))
	sink.draw_rect(Rect2(-496, 26, 646, 2), Color("846442"))
	sink.draw_line(Vector2(99, 40), Vector2(207, -7), Color("1b1c22"), 13.0, true)
	sink.draw_line(Vector2(105, 43), Vector2(207, -3), Color("9d7444"), 1.6, true)
	sink.draw_line(Vector2(140, 25), Vector2(248, -13), Color("38282a"), 7.0, true)
	var roof: PackedVector2Array = PackedVector2Array([
		Vector2(-496, -192), Vector2(-28, -192), Vector2(39, -148),
		Vector2(111, -107), Vector2(177, -78), Vector2(226, -66),
		Vector2(258, -64), Vector2(286, -68), Vector2(307, -76),
		Vector2(323, -94), Vector2(330, -111), Vector2(336, -102),
		Vector2(330, -78), Vector2(316, -54), Vector2(294, -32),
		Vector2(258, -15), Vector2(210, -4), Vector2(125, 6), Vector2(-496, 7)
	])
	var roof_uv: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in roof:
		roof_uv.append((point + Vector2(680, 220)) / 1024.0)
	sink.draw_colored_polygon(roof, Color("647577"), roof_uv, GRANITE)
	var ribs: PackedVector2Array = PackedVector2Array()
	for tile in range(-17, 16):
		var slope: float = maxf(0.0, float(tile) / 16.0)
		var crest: Vector2 = Vector2(tile * 9 - 52, -185 + 70 * slope)
		var end: Vector2 = Vector2(tile * 16, -10 - 20 * slope * slope)
		ribs.append(crest)
		ribs.append(end)
	sink.draw_multiline(ribs, Color("0c1b28d9"), 5.0)
	sink.draw_multiline(ribs, Color("55768288"), 1.5)
	var lip: PackedVector2Array = PackedVector2Array([
		Vector2(-496, -6), Vector2(84, -6), Vector2(167, -11),
		Vector2(228, -20), Vector2(268, -30), Vector2(298, -45),
		Vector2(318, -67), Vector2(330, -95)
	])
	sink.draw_polyline(lip, Color("0a141f"), 13.0, true)
	sink.draw_polyline(lip, Color("59686a"), 3.0, true)
	sink.draw_polyline(PackedVector2Array([
		Vector2(-20, -190), Vector2(40, -148), Vector2(111, -107),
		Vector2(177, -78), Vector2(226, -66), Vector2(258, -64),
		Vector2(286, -68), Vector2(307, -76), Vector2(323, -94), Vector2(330, -111)
	]), Color("839991"), 3.5, true)
	sink.draw_polyline(PackedVector2Array([
		Vector2(171, -8), Vector2(233, -16), Vector2(271, -26),
		Vector2(300, -41), Vector2(322, -67), Vector2(331, -88)
	]), Color("bc9460"), 2.0, true)
	sink.draw_circle(Vector2(330, -111), 4.5, Color("bd996a"))


func _draw_bell(hook: Vector2, drop: float) -> void:
	var base: Vector2 = hook + Vector2(0, drop)
	sink.draw_line(hook + Vector2(0, -16), base, Color("262527"), 2.0)
	sink.draw_line(base, base + Vector2(0, 36), Color("795238"), 1.5)
	sink.draw_colored_polygon(PackedVector2Array([
		base + Vector2(-8, 1), base + Vector2(-11, 13), base + Vector2(-16, 18),
		base + Vector2(16, 18), base + Vector2(11, 13), base + Vector2(8, 1)
	]), Color("42332d"))
	sink.draw_line(base + Vector2(-9, 1), base + Vector2(9, 1), Color("a88756"), 3.0)
	sink.draw_line(base + Vector2(-15, 16), base + Vector2(15, 16), Color("cb9e5e"), 2.0)
	sink.draw_line(base + Vector2(7, 3), base + Vector2(10, 13), Color("bc8a55"), 2.0, true)
	sink.draw_circle(base + Vector2(0, 20), 3.0, Color("bf8e4b"))
	sink.draw_colored_polygon(PackedVector2Array([
		base + Vector2(0, 31), base + Vector2(4, 38), base + Vector2(3, 48),
		base + Vector2(9, 66), base + Vector2(-1, 56), base + Vector2(-4, 42)
	]), Color("804238"))


func _draw_cliffs() -> void:
	_draw_outcrop(Rect2(-436, 497, 586, 136), Color("627270"))
	sink.draw_texture_rect(LAMP, Rect2(23, 415, 81, 100), false, Color("b6aba1"))
	sink.draw_texture_rect(FERN, Rect2(65, 477, 152, 62), false, Color("4b6c6b"))
	sink.draw_set_transform(Vector2(1280, 0), 0.0, Vector2(-1, 1))
	_draw_outcrop(Rect2(-464, 504, 630, 145), Color("6f7976"))
	sink.draw_texture_rect(LAMP, Rect2(49, 394, 105, 129), false, Color("cabca8"))
	sink.draw_texture_rect(FERN, Rect2(32, 482, 182, 74), false, Color("57706a"))
	sink.draw_set_transform(Vector2.ZERO)
	sink.draw_texture_rect(MIST, Rect2(24, 508, 762, 94), false, Color("8daeb17e"))
	sink.draw_texture_rect(MIST, Rect2(630, 492, 683, 112), false, Color("779aa68e"))
	_wash(Rect2(-BLEED, 459, WIDTH, FLOOR_Y - 459), Color("09182600"), Color("091826dc"))


func _draw_outcrop(box: Rect2, tint: Color) -> void:
	var uv: PackedVector2Array = PackedVector2Array([
		Vector2(0, 0), Vector2(0.97, 0), Vector2(0.965, 0.09),
		Vector2(0.995, 0.16), Vector2(0.99, 0.26), Vector2(1, 0.31),
		Vector2(0.983, 0.38), Vector2(0.98, 0.52), Vector2(0.956, 0.67),
		Vector2(0.95, 0.83), Vector2(0.92, 1), Vector2(0, 1)
	])
	var contour: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in uv:
		contour.append(box.position + point * box.size)
	sink.draw_colored_polygon(contour, tint, uv, LEDGE)


func _draw_steps() -> void:
	sink.draw_texture_rect(GRANITE, Rect2(-BLEED, FLOOR_Y, WIDTH, 404), false, Color("4c5b61"))
	sink.draw_texture_rect(LEDGE, Rect2(-BLEED, 606, 942, 228), false, Color("88918a"))
	sink.draw_set_transform(Vector2(1280, 0), 0.0, Vector2(-1, 1))
	sink.draw_texture_rect(LEDGE, Rect2(-BLEED, 606, 956, 232), false, Color("737e7e"))
	sink.draw_set_transform(Vector2.ZERO)
	var top: float = FLOOR_Y + 29
	for tier in 6:
		var height: float = 24.0 + 5.0 * tier
		var inset: float = 341.0 - (top - FLOOR_Y) * 0.83
		_draw_course(Rect2(inset, top, 1280 - 2 * inset, height), tier + 1)
		top += height
	_draw_stringer(0, 1)
	_draw_stringer(1280, -1)
	_draw_course(Rect2(-BLEED, FLOOR_Y, WIDTH, 29), 0)
	sink.draw_texture_rect(FERN, Rect2(-87, 608, 377, 153), false, Color("445d5e"))
	sink.draw_set_transform(Vector2(1280, 0), 0.0, Vector2(-1, 1))
	sink.draw_texture_rect(FERN, Rect2(-98, 631, 342, 139), false, Color("394e50"))
	sink.draw_set_transform(Vector2.ZERO)
	_wash(Rect2(-BLEED, 624, WIDTH, 100), Color("07131c00"), Color("07131c7e"))
	_wash(Rect2(-BLEED, 724, WIDTH, 112), Color("07131c7e"), INK)
	sink.draw_rect(Rect2(-BLEED, 836, WIDTH, 160), INK)
	sink.draw_rect(Rect2(-BLEED, FLOOR_Y - 2, WIDTH, 3), Color("a9bab0"))
	sink.draw_rect(Rect2(LEFT, FLOOR_Y - 1, RIGHT - LEFT, 1), Color("dbe0ca"))


func _draw_course(box: Rect2, tier: int) -> void:
	var tread: float = floorf(box.size.y * 0.56)
	var edge: float = box.position.y + tread
	var width: float = box.size.x
	var left: float = box.position.x
	var surface: Rect2 = Rect2(left, box.position.y, width, tread)
	var face: Rect2 = Rect2(left, edge, width, box.size.y - tread)
	var sample_y: float = float(tier * 139)
	sink.draw_texture_rect_region(GRANITE, surface, Rect2(0, sample_y, 1024, 58), Color("b7c8bc"))
	sink.draw_texture_rect_region(GRANITE, face, Rect2(0, sample_y + 58, 1024, 64), Color("7f908e"))
	var light: Color = Color("9eafa490") if tier == 0 else Color("8a9f975f")
	_wash(surface, Color("182a3697"), light)
	_wash(face, Color("071723db"), Color("14253258"))
	sink.draw_rect(Rect2(left, edge - 1, width, 1.5), Color("a2aca097"))
	sink.draw_rect(Rect2(left, box.end.y - 2, width, 2), Color("081722"))
	var cracks: PackedVector2Array = PackedVector2Array()
	var bevels: PackedVector2Array = PackedVector2Array()
	var span: float = 143.0 + tier * 12
	for joint in range(-8, 9):
		var across: float = joint + (0.28 if tier % 2 == 0 else 0.79)
		var offset: float = 16.0 * sin(joint * 11.2 + tier * 17.0)
		var seam: float = 640.0 + span * across + offset
		if seam < left + 12 or seam > box.end.x - 12:
			continue
		var back: Vector2 = Vector2(seam - (seam - 640) * 0.032, box.position.y)
		var lip: Vector2 = Vector2(seam, edge)
		var base: Vector2 = Vector2(seam + 0.12 * offset, box.end.y)
		cracks.append_array(PackedVector2Array([back, lip, lip, base]))
		bevels.append(back + Vector2(2, 0))
		bevels.append(lip + Vector2(2, 0))
		bevels.append(lip + Vector2(4, -1))
		bevels.append(lip + Vector2(30 + offset, -1))
	sink.draw_multiline(cracks, Color("0b1b26cf"), 2.0)
	sink.draw_multiline(bevels, Color("b9c8b567"), 1.2)


func _draw_stringer(origin: float, facing: float) -> void:
	sink.draw_set_transform(Vector2(origin, 0), 0.0, Vector2(facing, 1))
	var crown: PackedVector2Array = PackedVector2Array([
		Vector2(268, 616), Vector2(332, 616), Vector2(154, 836), Vector2(37, 836)
	])
	var uv: PackedVector2Array = PackedVector2Array([
		Vector2(0.1, 0.0), Vector2(0.29, 0.0), Vector2(0.72, 1.0), Vector2(0.46, 1.0)
	])
	sink.draw_colored_polygon(crown, Color("bdcbc2"), uv, GRANITE)
	sink.draw_line(Vector2(326, 621), Vector2(155, 836), Color("081622"), 9.0, true)
	sink.draw_line(Vector2(327, 621), Vector2(151, 836), Color("738687"), 2.5, true)
	sink.draw_line(Vector2(266, 621), Vector2(43, 836), Color("485963"), 4.0, true)
	sink.draw_line(Vector2(220, 666), Vector2(286, 673), Color("0d1c27"), 3.0, true)
	sink.draw_set_transform(Vector2.ZERO)


func _draw_frame() -> void:
	_wash(Rect2(-BLEED, 0, WIDTH, 193), INK, Color("07131c7c"))
	_wash(Rect2(-BLEED, 193, WIDTH, 98), Color("07131c7c"), Color("07131c00"))
	_wash(Rect2(-BLEED, 0, BLEED, 836), INK, Color("07131c4f"), true)
	_wash(Rect2(0, 0, 176, 836), Color("07131c4f"), Color("07131c00"), true)
	_wash(Rect2(1104, 0, 176, 836), Color("07131c00"), Color("07131c4f"), true)
	_wash(Rect2(1280, 0, BLEED, 836), Color("07131c4f"), INK, true)

var sink = preload("res://render_sink.gd").new()
