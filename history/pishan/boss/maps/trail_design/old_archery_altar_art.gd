extends Node2D
## World-space scenery for the east trail. The pennants and plaques are static.

const INK := Color("202833")
const STONE := Color("414a55")
const EDGE := Color("737982")
const BRASS := Color("c49a58")
const GOLD := Color("ffe0a2")
const CLOTH := Color("933c36")
const CLOTH_SHADE := Color("632c2c")

func add_waypost(id: String, base: Vector2, text: String, text_side := 1) -> void:
	var post := _anchor(id, base)
	_pennant(post, Vector2(0, -6), 98.0)
	_stroke(post, [Vector2(0, -45), Vector2(text_side * 42, -45)], STONE, 6.0)
	_plaque(post, text, Vector2(26 if text_side > 0 else -182, -62), Vector2(156, 35), 22)

func add_fork(base: Vector2, directions: String) -> void:
	var post := _anchor("ForkGuide", base)
	_pennant(post, Vector2.ZERO, 172.0)
	_stroke(post, [Vector2(0, -123), Vector2(34, -123)], STONE, 6.0)
	_plaque(post, "旧射坛", Vector2(26, -156), Vector2(172, 38), 25)
	_plaque(post, directions, Vector2(26, -115), Vector2(172, 76), 24)

func add_altar(base: Vector2) -> void:
	var altar := _anchor("BowAltar", base)
	# The stone cradle sits on the real pickup shelf. The pennants rise on
	# either side, while the crest leaves the existing pickup glint exposed.
	_polygon(altar, [Vector2(-43, 0), Vector2(-37, -19), Vector2(-24, -27), Vector2(24, -27), Vector2(37, -19), Vector2(43, 0)], INK)
	_polygon(altar, [Vector2(-35, -17), Vector2(-23, -26), Vector2(23, -26), Vector2(35, -17), Vector2(27, -11), Vector2(-27, -11)], EDGE)
	_polygon(altar, [Vector2(-25, -11), Vector2(25, -11), Vector2(31, -1), Vector2(-31, -1)], STONE)
	_stroke(altar, [Vector2(-20, -12), Vector2(20, -12)], BRASS, 2.0)
	_pennant(altar, Vector2(-76, 11), 189.0)
	_pennant(altar, Vector2(23, 0), 168.0)
	_plaque(altar, "旧射坛 · 后羿弓", Vector2(-108, -225), Vector2(216, 38), 25)

func _anchor(id: String, base: Vector2) -> Node2D:
	var anchor := Node2D.new()
	anchor.name = id
	anchor.position = base
	add_child(anchor)
	match id:
		"EastTurnWest":
			_grove(anchor, Vector2(-148, -43), 0.36, true)
		"EastTurnEast":
			_grove(anchor, Vector2(168, -38), 0.43, false)
		"BowAltar":
			_grove(anchor, Vector2(232, 34), 0.56, false)
	return anchor

func _grove(parent: Node2D, roots: Vector2, factor: float, mirrored: bool) -> void:
	var trees := Sprite2D.new()
	trees.texture = preload("res://maps/trail_design/east_wind/grove.png")
	trees.offset.y = -trees.texture.get_height() * 0.5
	trees.flip_h = mirrored
	trees.scale = Vector2.ONE * factor
	trees.position = roots
	trees.modulate = Color(0.84, 0.87, 0.94, 0.90)
	trees.z_as_relative = false
	trees.z_index = -1
	parent.add_child(trees)

func _pennant(parent: Node2D, base: Vector2, height: float) -> void:
	var pole := Node2D.new()
	pole.position = base
	parent.add_child(pole)
	_polygon(pole, [Vector2(-13, 0), Vector2(-10, -13), Vector2(-5, -20), Vector2(-5, -height), Vector2(5, -height), Vector2(5, -20), Vector2(10, -13), Vector2(14, 0)], INK)
	_stroke(pole, [Vector2(-3, -17), Vector2(-3, -height)], EDGE, 2.0)
	var top := Vector2(0, -height)
	if parent.name != &"ForkGuide":
		var flag := Sprite2D.new()
		flag.texture = preload("res://maps/trail_design/east_wind/pennant.png")
		flag.centered = false
		flag.position = top + Vector2(-17, -3)
		flag.scale = Vector2.ONE * 0.24
		pole.add_child(flag)
		return
	_polygon(pole, [top + Vector2(-9, -2), top + Vector2(29, -2), top + Vector2(32, 58), top + Vector2(16, 51), top + Vector2(-7, 59)], INK)
	_polygon(pole, [top + Vector2(-6, 1), top + Vector2(26, 1), top + Vector2(28, 53), top + Vector2(16, 47), top + Vector2(-4, 54)], CLOTH)
	_polygon(pole, [top + Vector2(20, 2), top + Vector2(26, 2), top + Vector2(28, 53), top + Vector2(16, 47)], CLOTH_SHADE)
	_stroke(pole, [top + Vector2(-12, 0), top + Vector2(32, 0)], BRASS, 4.0)
	_stroke(pole, [top + Vector2(4, 12), top + Vector2(15, 14), top + Vector2(20, 25), top + Vector2(15, 36), top + Vector2(4, 38), top + Vector2(4, 12)], GOLD, 2.0)

func _plaque(parent: Node2D, text: String, origin: Vector2, dimensions: Vector2, font_size: int) -> void:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", GOLD)
	var width := dimensions.x
	var height := dimensions.y
	var rim := [origin + Vector2(6, 0), origin + Vector2(width - 6, 0), origin + Vector2(width, 6), origin + Vector2(width, height - 6), origin + Vector2(width - 6, height), origin + Vector2(6, height), origin + Vector2(0, height - 6), origin + Vector2(0, 6)]
	_polygon(parent, rim, INK)
	_stroke(parent, rim + [rim[0]], BRASS, 1.5)
	label.position = origin
	label.size = Vector2(width, height)
	parent.add_child(label)

func _polygon(parent: Node2D, points: Array, color: Color) -> void:
	var shape := Polygon2D.new()
	shape.polygon = PackedVector2Array(points)
	shape.color = color
	shape.antialiased = true
	parent.add_child(shape)

func _stroke(parent: Node2D, points: Array, color: Color, width: float) -> void:
	var line := Line2D.new()
	line.points = PackedVector2Array(points)
	line.default_color = color
	line.width = width
	line.antialiased = true
	parent.add_child(line)
