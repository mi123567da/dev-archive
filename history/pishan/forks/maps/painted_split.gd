extends Node2D
## One physical fissure, separate from the optional trial's teleport shortcut.
const STATE_KEY := "central_split_open"
var host: Node2D
var spec: Dictionary
var opened := false
var closed_shapes: Array[CollisionPolygon2D] = []
var open_shapes: Array[CollisionPolygon2D] = []
var closed_art: Array[CanvasItem] = []
var open_art: Array[CanvasItem] = []
var cut: PackedVector2Array
var core: PackedVector2Array
var flow: Rect2
var overview_node: Node2D
var overview_status: Label
var seam: Line2D
var flash: Line2D
var age := 0.0
var strike_progress := 1.0:
	set(value):
		strike_progress = value
		queue_redraw()

func configure(map: Node2D) -> void:
	host = map
	spec = host.map_data.central_split
	cut = host._world_polygon(spec.channel)
	core = host._world_polygon(spec.core)
	flow = Rect2(host.pixel_to_world(spec.flow[0]), host.pixel_to_world(spec.flow[1]) - host.pixel_to_world(spec.flow[0]))
	# Split intersecting authored terrain once, retaining both versions for restart.
	for solid in host.map_data.solids:
		var body: StaticBody2D = host.bodies[String(solid.id)]
		for child in body.get_children():
			if not child is CollisionPolygon2D:
				continue
			var overlap := Geometry2D.intersect_polygons(child.polygon, cut)
			if overlap.is_empty():
				continue
			closed_shapes.append(child)
			var pieces := Geometry2D.clip_polygons(child.polygon, cut)
			var skin_name := "TerrainSkin_%s_%d" % [solid.id, int(String(child.name).get_slice("_", 1))]
			var original_skin := host.get_node_or_null(skin_name) as CanvasItem
			if original_skin != null:
				closed_art.append(original_skin)
			for piece in pieces:
				var replacement := CollisionPolygon2D.new()
				replacement.polygon = piece
				replacement.one_way_collision = child.one_way_collision
				replacement.disabled = true
				body.add_child(replacement)
				open_shapes.append(replacement)
				if original_skin != null:
					var skin: Polygon2D = host._add_terrain_skin(piece, String(solid.region), "split_"+String(solid.id), open_art.size())
					open_art.append(skin)
	var seal := _body("CentralMountainSeal", core)
	closed_shapes.append(seal.get_child(0))
	closed_art.append(_rock(core))
	for piece in Geometry2D.clip_polygons(core, cut):
		var wall := _body("SplitRockFace", piece)
		open_shapes.append(wall.get_child(0))
		open_art.append(_rock(piece))
	# A top ledge connects the existing summit to the fissure mouth.
	var ledge_points: PackedVector2Array = host._world_polygon(spec.approach)
	var ledge := _body("SummitSplitLedge", ledge_points)
	ledge.set_meta("one_way", true)
	ledge.get_child(0).one_way_collision = true
	_rock(ledge_points)
	seam = _line(PackedVector2Array([host.pixel_to_world(spec.top), host.pixel_to_world(spec.bottom)]), Color("526a79"), 5.0, self)
	flash = _line(PackedVector2Array([host.landmark_position("summit") + Vector2(0,-140), host.landmark_position("summit") + Vector2(0,160)]), Color("ffedbb"), 18.0, self)
	flash.hide()
	set_open(false)

func _body(label: String, polygon: PackedVector2Array) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = label
	body.add_to_group("solid_terrain")
	body.add_to_group("walkable_platforms")
	for key in ["one_way", "drop_through", "wall_climbable"]:
		body.set_meta(key, false)
	body.set_meta("region", "mountain")
	body.set_meta("platform_id", label)
	var shape := CollisionPolygon2D.new()
	shape.polygon = polygon
	body.add_child(shape)
	add_child(body)
	return body

func _rock(polygon: PackedVector2Array) -> Polygon2D:
	var skin := Polygon2D.new()
	skin.polygon = polygon
	skin.texture = host.STONE_TEXTURES.mountain
	skin.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	skin.uv = polygon
	skin.modulate = Color("8596ae")
	skin.z_index = -1
	add_child(skin)
	return skin

func _line(points: PackedVector2Array, tint: Color, width: float, parent: Node) -> Line2D:
	var line := Line2D.new()
	line.points = points
	line.default_color = tint
	line.width = width
	parent.add_child(line)
	return line

func build_overview(parent: Node2D) -> void:
	overview_node = Node2D.new()
	parent.add_child(overview_node)
	overview_status = host._label(parent, "", host.pixel_to_world([680, 78]), 145)
	_refresh_overview()

func _refresh_overview() -> void:
	if not is_instance_valid(overview_node):
		return
	for child in overview_node.get_children():
		child.queue_free()
	var shape := Polygon2D.new()
	shape.polygon = core
	shape.texture = host.STONE_TEXTURES.mountain
	shape.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	shape.uv = core
	shape.modulate = Color("8596ae")
	overview_node.add_child(shape)
	var approach := Polygon2D.new()
	approach.polygon = host._world_polygon(spec.approach)
	approach.color = Color("c4c2aa")
	overview_node.add_child(approach)
	if opened:
		var fissure := Polygon2D.new()
		fissure.polygon = cut
		fissure.color = Color("24575b")
		overview_node.add_child(fissure)
	_line(PackedVector2Array([host.pixel_to_world(spec.top), host.pixel_to_world(spec.bottom)]), Color("84efdc") if opened else Color("b6a582"), 24 if opened else 12, overview_node)
	overview_status.text = "中央已贯通 · 上升 / 下降" if opened else "中央山体封闭 · 从外侧登顶"
	overview_status.modulate = Color("84efdc") if opened else Color("e7ce9e")

func set_open(value: bool, animate: bool = false) -> void:
	opened = value
	for shape in closed_shapes:
		shape.set_deferred("disabled", value)
	for shape in open_shapes:
		shape.set_deferred("disabled", not value)
	for art in closed_art:
		art.visible = not value
	for art in open_art:
		art.visible = value
	if is_instance_valid(seam):
		seam.visible = not value
		seam.default_color = Color(0.4,0.95,0.82,0.6) if value else Color("526a79")
		seam.width = 10 if value else 5
	_refresh_overview()
	queue_redraw()
	if animate and value:
		strike_progress = 0.0
		create_tween().tween_property(self, "strike_progress", 1.0, 0.65)
		flash.show()
		flash.modulate.a = 1.0
		var tween := create_tween()
		tween.tween_property(flash, "modulate:a", 0.0, 0.7)
		tween.tween_callback(flash.hide)

func contains_player() -> bool:
	return opened and host.active_region == "mountain" and flow.has_point(host.player.global_position)

func drive_flow(delta: float) -> void:
	if not contains_player():
		return
	# Host runs before its player: compensate only for the upcoming gravity tick.
	var direction := Input.get_axis("move_up", "move_down")
	host.player.velocity.y = direction * 430.0 - host.player.GRAVITY * delta

func _process(delta: float) -> void:
	if not opened or host.session_paused or host.map_open or host.controls.settings_open:
		return
	age += delta
	queue_redraw()

func _draw() -> void:
	if not opened:
		return
	draw_colored_polygon(cut, Color(0.25,0.8,0.7,0.08))
	# Sparse authored wisps indicate the actual usable shaft; no new assets.
	for i in 36:
		var y := flow.position.y + fposmod(i * 97.0 - age * 90.0, flow.size.y)
		var x := flow.get_center().x + sin(i*2.3 + age)*28.0
		draw_line(Vector2(x,y+22),Vector2(x+8,y),Color(0.45,0.94,0.87,0.5),3.0)
	if strike_progress < 1.0:
		var start: Vector2 = host.pixel_to_world(spec.top)
		var end: Vector2 = start.lerp(host.pixel_to_world(spec.bottom), strike_progress)
		draw_line(start, end, Color(1.0,0.9,0.65,1.0-strike_progress*0.7),18.0)
