extends Node2D
## Paints the east ridge cues over the same surface points used by the map collision.

const ALTAR_ART := preload("res://maps/trail_design/old_archery_altar_art.gd")
const GOLD := Color("f3ce82")
const STONE := Color("283648")
const RED := Color("ad493d")

func configure(map_data: Dictionary) -> void:
	name = "EastRidgeLandmarks"
	z_index = 2
	var scale_factor := float(map_data.scale)
	for solid in map_data.solids:
		if String(solid.id).begins_with("repair_ridge_step_"):
			_hide_road_art(String(solid.id))
			var left := _world(solid.surface[0], scale_factor)
			var right := _world(solid.surface[-1], scale_factor)
			var center := (left + right) * 0.5
			var points := PackedVector2Array()
			for point in solid.polygon:
				points.append(_world(point, scale_factor))
			_paint(self, points, STONE)
			_paint(self, PackedVector2Array([left, right, right + Vector2(-4, 4), left + Vector2(4, 4)]), GOLD)
			_sun(self, center + Vector2(0, 13), 5.0)
	var altar_art := ALTAR_ART.new()
	altar_art.name = "OldArcheryAltar"
	add_child(altar_art)
	for entry in map_data.east_ridge_markers:
		var marker := Node2D.new()
		marker.name = String(entry.id)
		marker.position = _world(entry.pos, scale_factor)
		add_child(marker)
		if marker.name == &"ForkSunstone":
			altar_art.add_fork(marker.position, String(entry.text))
		else:
			_add_sign(marker, String(entry.text), int(entry.ribbons))
	for route: Dictionary in map_data.main_route:
		if route.id != "central_to_east":
			continue
		for point: Dictionary in route.waypoints:
			match point.surface_id:
				"repair_landing_023":
					altar_art.add_waypost("EastAscent", _world(point.pos, scale_factor), "旧射坛 ↗")
				"repair_landing_025":
					altar_art.add_waypost("EastTurnWest", _world(point.pos, scale_factor), "↖ 旧射坛", -1)
				"repair_landing_026":
					altar_art.add_waypost("EastTurnEast", _world(point.pos, scale_factor), "旧射坛 ↗")
		break
	altar_art.add_altar(_world(map_data.landmarks.bow.pos, scale_factor))

func _hide_road_art(solid_id: String) -> void:
	# Use the thin painted stone above instead of the ordinary road's deep shelf.
	for child in get_parent().get_children():
		if child is CanvasItem and (child.name == "StoneSkin_" + solid_id or child.name == "RoadRim_" + solid_id or String(child.name).begins_with("TerrainSkin_%s_" % solid_id)):
			child.hide()

func _add_sign(marker: Node2D, text: String, ribbons: int) -> void:
	_paint(marker, PackedVector2Array([Vector2(-22, 0), Vector2(-13, -26), Vector2(-5, -31), Vector2(-5, -123), Vector2(5, -123), Vector2(5, -31), Vector2(17, -22), Vector2(24, 0)]), STONE)
	for index in ribbons:
		var x := 9.0 + 13.0 * index
		_paint(marker, PackedVector2Array([Vector2(x - 13, -112), Vector2(x + 8, -105), Vector2(x + 14, -54), Vector2(x + 6, -61), Vector2(x + 1, -52), Vector2(x - 4, -96)]), RED)
	_sun(marker, Vector2(0, -128), 11.0)
	var label := Label.new()
	label.text = text
	label.position = Vector2(30, -136)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_color", GOLD)
	label.add_theme_color_override("font_outline_color", STONE)
	label.add_theme_constant_override("outline_size", 7)
	marker.add_child(label)

func _sun(parent: Node2D, center: Vector2, radius: float) -> void:
	var points := PackedVector2Array()
	for index in 32:
		var length := radius * (1.55 if index % 4 == 0 else 1.0)
		points.append(center + Vector2.from_angle(TAU * index / 32.0) * length)
	_paint(parent, points, GOLD)

func _paint(parent: Node2D, points: PackedVector2Array, color: Color) -> void:
	var polygon := Polygon2D.new()
	polygon.polygon = points
	polygon.color = color
	polygon.antialiased = true
	parent.add_child(polygon)

func _world(point: Array, scale_factor: float) -> Vector2:
	return Vector2(point[0], point[1]) * scale_factor
