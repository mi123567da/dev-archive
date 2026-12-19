extends Node2D

const PLAYER_SCRIPT := preload("res://player.gd")
const TARGET_SCRIPT := preload("res://target.gd")
const MAP_DATA := preload("res://map_data.gd")
const WORLD_ART := preload("res://world_art.gd")
const SPAWN: Vector2 = MAP_DATA.SPAWN
const WORLD_BOUNDS: Rect2 = MAP_DATA.WORLD_BOUNDS
const MAP_RECT := Rect2(78.0, 92.0, 1124.0, 520.0)

var player: CharacterBody2D
var controls: Node
var bow_gate: StaticBody2D
var axe_gate: StaticBody2D
var map_panel: Control
var map_dot: ColorRect
var map_overview: Node2D
var objective: Label
var hint: Label
var dialogue: Label
var progress: Label
var controls_hint: Label
var help_panel: Panel
var help_button: Button
var hud_shortcuts: Label
var hint_panel: Panel
var dialogue_panel: Panel
var location_label: Label
var map_goal_label: Label
var _help_remaining := 8.0
var _help_pinned := false
var _presentation_input_suppressed := false
var _dialogue_remaining := 8.0
var _last_dialogue := ""
var _location_remaining := 0.0
var _last_location := ""
var map_close_label: Label
var portal_sign_a: Label
var portal_sign_b: Label
var met_mother := false
var has_bow := false
var has_axe := false
var saw_middle := false
var has_soul := false
var won := false
var targets_destroyed := 0
var map_open := false
var portal_cooldown := 0.0
var active_region := "mountain"
var checkpoint_positions: Dictionary = {"mountain": MAP_DATA.SPAWN, "underworld": MAP_DATA.LANDMARKS.portal_b}
var checkpoint_names: Dictionary = {"mountain": "山脚", "underworld": "幽冥门庭"}
var _pending_checkpoint_key := ""
var _platform_serial := 0
var main_route_platforms: Array = MAP_DATA.sampled_routes(MAP_DATA.MAIN_ROUTE_PLATFORMS)
var exploration_platforms: Array = MAP_DATA.sampled_routes(MAP_DATA.EXPLORATION_PLATFORMS)
var landmarks: Dictionary = MAP_DATA.LANDMARKS.duplicate(true)
var geometry_data: Dictionary = MAP_DATA.world_geometry()
var rooms: Array = geometry_data.rooms
var corridors: Array = geometry_data.corridors
var room_graph: Dictionary = geometry_data.room_graph
var terrain_polygons: Array = geometry_data.terrain_polygons
var traversal_routes: Dictionary = geometry_data.traversal_routes


func _ready() -> void:
	controls = preload("res://controls_manager.gd").new()
	controls.name = "ControlsManager"
	add_child(controls)
	controls.modal_changed.connect(_on_controls_modal_changed)
	controls.device_changed.connect(_on_controls_changed)
	controls.bindings_changed.connect(_on_controls_changed)
	_build_world()
	_build_player()
	_build_hud()
	_update_objective()


func _draw() -> void:
	pass # The generated parallax scenery draws the background.


func _build_world() -> void:
	_build_terrain()
	WORLD_ART.add_room_decor(self, rooms)
	for platform_data in exploration_platforms:
		_platform(platform_data)
		_sign(platform_data.a + Vector2(-30,-100), "下穿短台", Color("f3cf78"), 15)
	var bow_data: Dictionary = MAP_DATA.GATES["bow_gate"]
	var axe_data: Dictionary = MAP_DATA.GATES["axe_gate"]
	bow_gate = _wall(bow_data.position, bow_data.size, Color("278fe0"), "bow_gate")
	axe_gate = _wall(axe_data.position, axe_data.size, Color("278fe0"), "axe_gate")
	for key in landmarks:
		WORLD_ART.add_accent(self, key, landmarks[key], 1.0)
		if String(key).begins_with("portal_"):
			_portal_visual(key, landmarks[key])
		else:
			_landmark(key, landmarks[key])
	_sign(MAP_DATA.GATES.bow_gate.position + Vector2(-150,-200), "弓门", Color("d6efff"), 21)
	_sign(MAP_DATA.GATES.axe_gate.position + Vector2(-150,-200), "斧门", Color("d6efff"), 21)
	portal_sign_a = _sign(landmarks.portal_a + Vector2(-100,-125), "", Color("e6bcff"), 19)
	portal_sign_b = _sign(landmarks.portal_b + Vector2(-100,-125), "", Color("e6bcff"), 19)
	_sign(Vector2(2840, 1910), "向左寻找母亲残魂", Color("dbc3f0"), 22)
	for target_position in [Vector2(10500, -958), Vector2(3600, -563), Vector2(4700, -1400)]:
		var target := StaticBody2D.new()
		target.set_script(TARGET_SCRIPT)
		target.position = target_position
		target.destroyed.connect(_on_target_destroyed)
		add_child(target)
	queue_redraw()


func _build_terrain() -> void:
	var chunk_bodies: Dictionary = {}
	for terrain in terrain_polygons:
		var chunk_key: String = "%s_%d" % [terrain.kind, terrain.chunk]
		var body: StaticBody2D
		if not chunk_bodies.has(chunk_key):
			body = StaticBody2D.new()
			body.name = "SolidMass_" + chunk_key
			body.add_to_group("solid_terrain")
			body.add_to_group("walkable_platforms")
			body.set_meta("platform_id", chunk_key)
			body.set_meta("platform_kind", terrain.kind)
			body.set_meta("one_way", false)
			body.set_meta("drop_through", false)
			body.set_meta("platform_thickness", 1000.0)
			body.set_meta("platform_points", PackedVector2Array())
			add_child(body)
			chunk_bodies[chunk_key] = body
		else:
			body = chunk_bodies[chunk_key]
		var collision := CollisionPolygon2D.new()
		collision.name = "Collision_" + String(terrain.id)
		collision.polygon = terrain.polygon
		collision.set_meta("terrain_id", terrain.id)
		collision.set_meta("one_way", false)
		body.add_child(collision)
		var rock := Polygon2D.new()
		rock.name = "Rock_" + String(terrain.id)
		rock.polygon = terrain.polygon
		rock.set_meta("terrain_id", terrain.id)
		WORLD_ART.skin_terrain(rock, terrain.kind)
		body.add_child(rock)
	for room in rooms:
		var space := Node2D.new()
		space.name = "Space_" + String(room.id)
		space.add_to_group("room_spaces")
		space.set_meta("room_id", room.id)
		space.set_meta("room_polygon", room.polygon)
		space.set_meta("room_kind", room.kind)
		space.set_meta("region", room.region)
		add_child(space)
	set_meta("surface_statistics", geometry_data.surface_statistics)


func _platform(platform_data: Dictionary) -> StaticBody2D:
	var a: Vector2 = platform_data.a
	var b: Vector2 = platform_data.b
	var points: PackedVector2Array = platform_data.points
	var kind := String(platform_data.kind)
	var thickness := float(platform_data.get("thickness", 86.0))
	var body := StaticBody2D.new()
	body.name = String(platform_data.id)
	body.add_to_group("walkable_platforms")
	body.set_meta("platform_id", String(platform_data.id))
	body.set_meta("platform_kind", kind)
	body.set_meta("platform_a", a)
	body.set_meta("platform_b", b)
	body.set_meta("platform_points", points)
	body.set_meta("platform_thickness", thickness)
	body.set_meta("one_way", bool(platform_data.get("one_way", false)))
	body.set_meta("drop_through", bool(platform_data.get("drop_through", platform_data.get("one_way", false))))
	add_child(body)
	var surface_color := Color("526875" if kind == "mountain" else "5a6570" if kind == "peak" else "4c4665" if kind == "underworld" else "74705c")
	var front_points := PackedVector2Array()
	for index in points.size() - 1:
		var p0: Vector2 = points[index]
		var p1: Vector2 = points[index + 1]
		var left := p0 if p0.x <= p1.x else p1
		var right := p1 if p0.x <= p1.x else p0
		var quad := PackedVector2Array([left, right, right + Vector2(0, thickness), left + Vector2(0, thickness)])
		var collision := CollisionPolygon2D.new()
		collision.name = "Collision_%02d" % index
		collision.polygon = quad
		collision.one_way_collision = bool(platform_data.get("one_way", false))
		body.add_child(collision)
		var visual := Polygon2D.new()
		visual.polygon = quad
		visual.color = surface_color
		body.add_child(visual)
		if index == 0:
			front_points.append(left + Vector2(0, thickness))
		front_points.append(right + Vector2(0, thickness))
	var top_edge := Line2D.new()
	top_edge.name = "SurfaceLine"
	top_edge.points = points
	var edge_tint := Color("f3cf78")
	var one_way := bool(platform_data.get("one_way", false))
	top_edge.width = 3.0 if one_way else (8.0 if kind != "side_path" else 5.0)
	top_edge.default_color = edge_tint.darkened(0.48) if one_way else edge_tint
	body.add_child(top_edge)
	if one_way:
		_add_dashes(body, points, edge_tint, 7.0 if kind != "side_path" else 4.0)
	var front_edge := Line2D.new()
	front_edge.points = front_points
	front_edge.width = 3.0
	front_edge.default_color = Color("354a57" if kind != "underworld" else "322e47")
	body.add_child(front_edge)
	return body


func _add_dashes(parent: Node, points: PackedVector2Array, tint: Color, width: float) -> void:
	for index in range(0, points.size() - 1, 2):
		var dash := Line2D.new()
		dash.name = "OneWayDash_%03d" % index
		dash.points = PackedVector2Array([points[index], points[index + 1]])
		dash.width = width
		dash.default_color = tint
		dash.begin_cap_mode = Line2D.LINE_CAP_ROUND
		dash.end_cap_mode = Line2D.LINE_CAP_ROUND
		parent.add_child(dash)


func _wall(at: Vector2, size: Vector2, tint: Color, gate_id: String) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = gate_id
	body.position = at
	body.add_to_group("ability_gates")
	body.set_meta("gate_id", gate_id)
	body.set_meta("required_item", "bow" if gate_id == "bow_gate" else "axe")
	var collision := CollisionShape2D.new()
	collision.name = "GateCollision"
	var shape := RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	var visual := Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-size.x / 2.0, -size.y / 2.0), Vector2(size.x / 2.0, -size.y / 2.0),
		Vector2(size.x / 2.0, size.y / 2.0), Vector2(-size.x / 2.0, size.y / 2.0),
	])
	visual.color = tint
	body.add_child(visual)
	var fracture := Line2D.new()
	fracture.points = PackedVector2Array([
		Vector2(-size.x * 0.32, -size.y * 0.43), Vector2(size.x * 0.05, -size.y * 0.18),
		Vector2(-size.x * 0.1, size.y * 0.02), Vector2(size.x * 0.32, size.y * 0.33),
	])
	fracture.width = 5.0
	fracture.default_color = Color("a8e5ff")
	body.add_child(fracture)
	var seam := Line2D.new()
	seam.points = PackedVector2Array([
		Vector2(-size.x * 0.42, size.y * 0.2), Vector2(-size.x * 0.1, size.y * 0.27),
		Vector2(size.x * 0.43, size.y * 0.23),
	])
	seam.width = 3.0
	seam.default_color = Color("164b75")
	body.add_child(seam)
	add_child(body)
	return body


func _landmark(key: String, at: Vector2) -> void:
	var marker := Node2D.new()
	marker.position = at + Vector2(0, -96)
	marker.name = "Landmark_%s" % key
	var ring := Polygon2D.new()
	var points := PackedVector2Array()
	for index in 24:
		var angle := float(index) * TAU / 24.0
		points.append(Vector2(cos(angle), sin(angle)) * 13.0)
	ring.polygon = points
	ring.color = Color("f2ca73" if key in ["bow", "forge", "summit"] else Color("d8b8ea"))
	marker.add_child(ring)
	var center := Polygon2D.new()
	center.polygon = PackedVector2Array([Vector2(0, -11), Vector2(11, 0), Vector2(0, 11), Vector2(-11, 0)])
	center.color = Color("fff0c3")
	marker.add_child(center)
	add_child(marker)
	var names := {
		"mother_foot": "母亲幻影", "bow": "后羿弓", "forge": "铁匠 · 开山斧",
		"mother_middle": "中峰 · 母亲封印", "soul": "母亲残魂", "summit": "最终劈山",
	}
	var name_label := _sign(at + Vector2(-110, -143), names[key], Color("fff0c9"), 18)
	name_label.size = Vector2(220, 30)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _portal_visual(key: String, at: Vector2) -> void:
	var portal := Node2D.new()
	portal.name = "Portal_%s" % key
	portal.position = at + Vector2(0, -34)
	var halo := Polygon2D.new()
	var halo_points := PackedVector2Array()
	for index in 32:
		var angle := float(index) * TAU / 32.0
		halo_points.append(Vector2(cos(angle) * 31.0, sin(angle) * 39.0))
	halo.polygon = halo_points
	halo.color = Color("572b84")
	portal.add_child(halo)
	var ring := Line2D.new()
	var ring_points := PackedVector2Array()
	for index in 33:
		var angle := float(index) * TAU / 32.0
		ring_points.append(Vector2(cos(angle) * 25.0, sin(angle) * 33.0))
	ring.points = ring_points
	ring.width = 7.0
	ring.default_color = Color("ce87ff")
	portal.add_child(ring)
	var core := Polygon2D.new()
	core.polygon = halo_points
	core.scale = Vector2(0.48, 0.48)
	core.color = Color("221b38")
	portal.add_child(core)
	add_child(portal)


func _sign(at: Vector2, value: String, tint: Color, size := 22) -> Label:
	var label := Label.new()
	label.text = value
	label.position = at
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_shadow_color", Color("10202b"))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	add_child(label)
	return label


func _build_player() -> void:
	player = CharacterBody2D.new()
	player.set_script(PLAYER_SCRIPT)
	player.name = "Player"
	player.position = SPAWN
	add_child(player)
	player.interact_requested.connect(_on_interact)
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	camera.limit_left = int(WORLD_BOUNDS.position.x)
	camera.limit_right = int(WORLD_BOUNDS.end.x)
	camera.limit_top = int(WORLD_BOUNDS.position.y)
	camera.limit_bottom = int(WORLD_BOUNDS.end.y)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.5
	camera.zoom = Vector2(1.08, 1.08)
	camera.position = Vector2(0, -90)
	camera.drag_vertical_enabled = true
	camera.drag_top_margin = 0.16
	camera.drag_bottom_margin = 0.12
	player.add_child(camera)
	camera.make_current()
	WORLD_ART.add_backdrop(self, camera)


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "HUD"
	add_child(canvas)
	var top_bar := _hud_panel(canvas, Vector2(16, 12), Vector2(1248, 46), 0.76)
	top_bar.name = "ObjectiveBar"
	var title := _label(canvas, "劈山", Vector2(30, 18), 23)
	title.add_theme_color_override("font_color", Color("f1daae"))
	objective = _label(canvas, "", Vector2(102, 24), 18)
	objective.size = Vector2(840, 26)
	objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	progress = _label(canvas, "", Vector2(984, 26), 14)
	help_button = Button.new()
	help_button.name = "ControlsHelpButton"
	help_button.text = "操作"
	help_button.position = Vector2(1178, 19)
	help_button.size = Vector2(74, 32)
	help_button.focus_mode = Control.FOCUS_NONE
	help_button.pressed.connect(_toggle_help)
	canvas.add_child(help_button)
	help_panel = _hud_panel(canvas, Vector2(884, 72), Vector2(380, 302), 0.94)
	help_panel.name = "ControlsHelpPanel"
	_label(help_panel, "操作帮助", Vector2(20, 15), 21)
	controls_hint = _label(help_panel, "", Vector2(20, 54), 16)
	controls_hint.size = Vector2(340, 240)
	controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_hint.add_theme_constant_override("line_spacing", 8)
	hud_shortcuts = _label(canvas, "", Vector2(884, 684), 14)
	hud_shortcuts.size = Vector2(368, 24)
	hud_shortcuts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	location_label = _label(canvas, "", Vector2(30, 72), 21)
	location_label.add_theme_color_override("font_color", Color("e7dfc9"))
	location_label.add_theme_constant_override("outline_size", 4)
	location_label.add_theme_color_override("font_outline_color", Color("10202b"))
	hint_panel = _hud_panel(canvas, Vector2(24, 590), Vector2(510, 40), 0.84)
	hint_panel.name = "InteractionPrompt"
	hint = _label(hint_panel, "", Vector2(14, 8), 18)
	dialogue_panel = _hud_panel(canvas, Vector2(24, 642), Vector2(816, 54), 0.9)
	dialogue_panel.name = "StoryNotice"
	dialogue = _label(dialogue_panel, "先与母亲幻影交谈。", Vector2(14, 8), 17)
	dialogue.size = Vector2(788, 42)
	dialogue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_last_dialogue = dialogue.text

	map_panel = Control.new()
	map_panel.name = "MapPanel"
	map_panel.visible = false
	map_panel.size = Vector2(1280, 720)
	canvas.add_child(map_panel)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.045, 0.075, 0.97)
	backdrop.size = Vector2(1280, 720)
	map_panel.add_child(backdrop)
	var map_title := _label(map_panel, "华山全图", Vector2(44, 24), 30)
	map_title.add_theme_color_override("font_color", Color("f3dca9"))
	map_overview = Node2D.new()
	map_overview.name = "MapOverview"
	map_overview.add_to_group("map_overview")
	map_panel.add_child(map_overview)
	var frame := ColorRect.new()
	frame.position = MAP_RECT.position - Vector2(3, 3)
	frame.size = MAP_RECT.size + Vector2(6, 6)
	frame.color = Color("263849")
	map_overview.add_child(frame)
	var field := ColorRect.new()
	field.position = MAP_RECT.position
	field.size = MAP_RECT.size
	field.color = Color("182733")
	map_overview.add_child(field)
	for terrain in terrain_polygons:
		_map_area(terrain, Color("283e49") if terrain.kind == "mountain" else Color("3b3049"), "overview_terrain")
	for corridor in corridors:
		_map_area(corridor, Color("82b0b0") if corridor.region == "mountain" else Color("a491bd"), "overview_corridors")
	for room in rooms:
		var area_tint := Color("d4b77f") if room.kind == "terrace" or room.kind == "summit" else Color("82b0b0") if room.region == "mountain" else Color("a491bd")
		if room.kind == "secret": area_tint = Color("c59661")
		_map_area(room, area_tint, "overview_rooms")
	for interior in geometry_data.interior_solids:
		_map_area(interior, Color("344654") if interior.kind == "mountain" else Color("42364d"), "overview_interior")
	for platform_data in main_route_platforms:
		_map_platform(platform_data, Color("a9504d"), 5.0)
	for platform_data in exploration_platforms:
		_map_platform(platform_data, Color("e3ac50"), 3.0)
	var portal_route := Line2D.new()
	portal_route.name = "PortalConnection"
	portal_route.add_to_group("overview_routes")
	portal_route.set_meta("route_id", "portal_connection")
	portal_route.points = PackedVector2Array([_world_to_map(landmarks.portal_a), _world_to_map(landmarks.portal_b)])
	portal_route.width = 2.0
	portal_route.default_color = Color("c19ade")
	map_overview.add_child(portal_route)
	for gate_id in ["bow_gate", "axe_gate"]:
		var gate_data: Dictionary = MAP_DATA.GATES[gate_id]
		var gate_mark := ColorRect.new()
		gate_mark.name = "Overview_%s" % gate_id
		gate_mark.position = _world_to_map(gate_data.position) - Vector2(7, 11)
		gate_mark.size = Vector2(14, 22)
		gate_mark.color = Color("279fe9")
		gate_mark.add_to_group("overview_gates")
		gate_mark.set_meta("gate_id", gate_id)
		map_overview.add_child(gate_mark)
		var gate_label := _label(map_overview, "弓门" if gate_id == "bow_gate" else "斧门", gate_mark.position + Vector2(10, -2), 13)
		gate_label.add_theme_color_override("font_color", Color("132434"))
		gate_label.add_theme_constant_override("outline_size", 2)
		gate_label.add_theme_color_override("font_outline_color", Color("d9e6e8"))
		gate_label.add_to_group("overview_regions")
		gate_label.set_meta("gate_id", gate_id)
		gate_mark.set_meta("overview_label", gate_label)
	for key in landmarks:
		var map_point := _world_to_map(landmarks[key])
		var dot := ColorRect.new()
		dot.position = map_point - Vector2(7, 7)
		dot.size = Vector2(14, 14)
		dot.color = Color("bd8bec") if String(key).begins_with("portal_") else Color("f4d277")
		dot.add_to_group("overview_landmarks")
		dot.set_meta("landmark_id", String(key))
		map_overview.add_child(dot)
		var name := _landmark_name(key)
		if name != "":
			var label_offsets := {
				"mother_foot": Vector2(-100, -24), "portal_a": Vector2(14, 10),
				"portal_b": Vector2(14, 10), "bow": Vector2(10, -20),
				"forge": Vector2(-92, -16), "mother_middle": Vector2(10, 18),
				"soul": Vector2(-72, -18), "summit": Vector2(10, -15),
			}
			var map_label := _label(map_overview, name, map_point + label_offsets.get(String(key), Vector2(10, -16)), 14)
			map_label.add_theme_color_override("font_color", Color("edf2e6"))
			map_label.add_theme_constant_override("outline_size", 2)
			map_label.add_theme_color_override("font_outline_color", Color("12202a"))
			map_label.add_to_group("overview_regions")
			map_label.set_meta("landmark_id", String(key))
	var overview_area_labels := [
		{"text": "山脚", "at": _world_to_map(landmarks.mother_foot) + Vector2(0, 30)},
		{"text": "东峰", "at": _world_to_map(landmarks.bow) + Vector2(-75, -40)},
		{"text": "西峰", "at": _world_to_map(landmarks.forge) + Vector2(-10, 30)},
		{"text": "中峰", "at": _world_to_map(landmarks.mother_middle) + Vector2(25, -40)},
		{"text": "山顶", "at": _world_to_map(landmarks.summit) + Vector2(75, 15)},
		{"text": "幽冥", "at": _world_to_map(landmarks.soul) + Vector2(160, 65)},
	]
	for area in overview_area_labels:
		var area_label := _label(map_overview, area.text, area.at, 18)
		area_label.add_theme_color_override("font_color", Color("c2d7da"))
		area_label.add_theme_constant_override("outline_size", 3)
		area_label.add_theme_color_override("font_outline_color", Color("182b3a"))
		area_label.add_to_group("overview_regions")
	map_dot = ColorRect.new()
	map_dot.name = "PlayerMapDot"
	map_dot.color = Color("ffffff")
	map_dot.size = Vector2(12, 12)
	map_overview.add_child(map_dot)
	var player_border := Line2D.new()
	player_border.points = PackedVector2Array([Vector2(-4, -4), Vector2(16, -4), Vector2(16, 16), Vector2(-4, 16), Vector2(-4, -4)])
	player_border.width = 3.0
	player_border.default_color = Color("50f0e2")
	map_dot.add_child(player_border)
	var player_map_label := _label(map_dot, "你", Vector2(-1, 18), 14)
	player_map_label.add_theme_constant_override("outline_size", 3)
	player_map_label.add_theme_color_override("font_outline_color", Color("12202a"))
	_map_legend(map_panel, Vector2(48, 630), [
		{"color": "283e49", "text": "岩体"}, {"color": "82b0b0", "text": "洞室 / 通道"},
		{"color": "d4b77f", "text": "露台"}, {"color": "c59661", "text": "秘密空间"},
		{"color": "a491bd", "text": "幽冥"},
	])
	_map_legend(map_panel, Vector2(690, 630), [
		{"color": "f4d277", "text": "故事地点"}, {"color": "279fe9", "text": "未开门"},
		{"color": "49a77f", "text": "已开 / 已完成"}, {"color": "bd8bec", "text": "A ↔ B"},
	])
	map_goal_label = _label(map_panel, "", Vector2(360, 676), 16)
	map_close_label = _label(map_panel, "", Vector2(48, 676), 16)
	_refresh_control_prompts()
	_update_map_dot()


func _map_area(data: Dictionary, tint: Color, group_name: String) -> void:
	var shape := Polygon2D.new()
	shape.name = "Overview_" + String(data.id)
	var transformed := PackedVector2Array()
	for point in data.polygon:
		transformed.append(_world_to_map(point))
	shape.polygon = transformed
	shape.color = tint
	shape.add_to_group(group_name)
	shape.set_meta("source_id", data.id)
	shape.set_meta("world_polygon", data.polygon)
	map_overview.add_child(shape)


func _map_platform(platform_data: Dictionary, tint: Color, width: float) -> void:
	var line := Line2D.new()
	line.name = "Route_%s" % String(platform_data.id)
	line.visible = false # Optional debug centerlines; the map is filled space geometry.
	line.set_meta("platform_id", String(platform_data.id))
	line.add_to_group("overview_routes")
	line.set_meta("route_id", String(platform_data.id))
	line.set_meta("route_kind", String(platform_data.kind))
	var map_points := PackedVector2Array()
	for point in platform_data.points:
		map_points.append(_world_to_map(point))
	line.points = map_points
	var one_way := bool(platform_data.get("one_way", false))
	line.width = width * 0.55 if one_way else width
	line.default_color = tint.darkened(0.48) if one_way else tint
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	map_overview.add_child(line)
	if one_way:
		_add_dashes(map_overview, map_points, tint, width)


func _world_to_map(world_point: Vector2) -> Vector2:
	var normalized_x := (world_point.x - WORLD_BOUNDS.position.x) / WORLD_BOUNDS.size.x
	var normalized_y := (world_point.y - WORLD_BOUNDS.position.y) / WORLD_BOUNDS.size.y
	return MAP_RECT.position + Vector2(normalized_x * MAP_RECT.size.x, normalized_y * MAP_RECT.size.y)


func _label(parent: Node, value: String, at: Vector2, size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.position = at
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color("eaf3ee"))
	parent.add_child(label)
	return label


func _prompt(action: String) -> String:
	return controls.prompt(action) if controls != null else action


func _refresh_control_prompts() -> void:
	if controls_hint != null:
		controls_hint.text = "移动  %s / %s\n跳跃  %s×2\n互动  %s     射箭  %s\n传送  %s     全图  %s\n下穿短台  %s + %s\n\n金色短台可以下穿。\nEsc / Start 修改按键。" % [
			_prompt("move_left"), _prompt("move_right"), _prompt("jump"), _prompt("interact"),
			_prompt("shoot"), _prompt("move_up"), _prompt("map"), _prompt("move_down"), _prompt("jump")
		]
	if hud_shortcuts != null:
		hud_shortcuts.text = "%s 全图   ·   %s 设置" % [_prompt("map"), "Start" if controls.active_device == "gamepad" else "Esc"]
	if map_close_label != null:
		map_close_label.text = "%s 关闭全图 · 已暂停" % _prompt("map")
	if portal_sign_a != null:
		portal_sign_a.text = "传送门 A  %s" % _prompt("move_up")
	if portal_sign_b != null:
		portal_sign_b.text = "传送门 B  %s" % _prompt("move_up")
	if objective != null:
		_update_objective()
	if hint != null:
		_update_hint()


func _on_controls_changed(_device := "") -> void:
	_refresh_control_prompts()


func _on_controls_modal_changed(open: bool) -> void:
	if player != null:
		player.controls_frozen = map_open or open
		if open:
			player.velocity = Vector2.ZERO


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("map") and not event.is_echo() and not controls.settings_open:
		map_open = not map_open
		map_panel.visible = map_open
		player.controls_frozen = map_open or controls.settings_open
		if map_open:
			player.velocity = Vector2.ZERO
		else:
			_update_map_dot()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if player == null:
		return
	var suppress_world_input: bool = controls.consume_world_input_suppression()
	suppress_world_input = suppress_world_input or _presentation_input_suppressed
	_presentation_input_suppressed = false
	portal_cooldown = maxf(0.0, portal_cooldown - delta)
	if not suppress_world_input and not map_open and not controls.settings_open and Input.is_action_just_pressed("move_up"):
		_try_portal_transfer()
	var outside_x := player.global_position.x < WORLD_BOUNDS.position.x - 200.0 or player.global_position.x > WORLD_BOUNDS.end.x + 200.0
	var fell := player.global_position.y > (WORLD_BOUNDS.end.y - 180.0 if active_region == "underworld" else 850.0)
	if fell or outside_x:
		var fallback: Vector2 = landmarks.portal_b if active_region == "underworld" else SPAWN
		var reset_to: Vector2 = checkpoint_positions.get(active_region, fallback)
		player.global_position = reset_to
		player.reset_air_jumps()
		player.controls_frozen = map_open or controls.settings_open
		var camera := player.get_node_or_null("Camera2D") as Camera2D
		if camera != null:
			camera.reset_smoothing()
		_pending_checkpoint_key = ""
		dialogue.text = "失足，已返回「%s」。" % checkpoint_names.get(active_region, "山脚")
	_update_hint()
	_update_map_dot()
	_update_presentation(delta)
	_update_pending_checkpoint()


func _update_hint() -> void:
	if hint == null:
		return
	var nearby := _nearby_landmark()
	if nearby in ["portal_a", "portal_b"]:
		hint.text = "%s 使用传送门：%s" % [_prompt("move_up"), _landmark_name(nearby)]
	elif nearby != "":
		hint.text = "%s 互动：%s" % [_prompt("interact"), _landmark_name(nearby)]
	else:
		hint.text = ""
	hint_panel.visible = not hint.text.is_empty() and not map_open and not controls.settings_open


func _update_map_dot() -> void:
	if map_dot == null or player == null:
		return
	map_dot.position = _world_to_map(player.global_position) - map_dot.size * 0.5
	for gate_mark in get_tree().get_nodes_in_group("overview_gates"):
		var gate_id := String(gate_mark.get_meta("gate_id"))
		var is_open := has_bow if gate_id == "bow_gate" else has_axe
		gate_mark.color = Color("49a77f") if is_open else Color("279fe9")
		var gate_label := gate_mark.get_meta("overview_label") as Label
		if gate_label != null:
			gate_label.text = ("弓门·已开" if is_open else "弓门·关闭") if gate_id == "bow_gate" else ("斧门·已开" if is_open else "斧门·关闭")


func _landmark_name(key: String) -> String:
	var names := {
		"mother_foot": "母亲幻影", "bow": "后羿弓", "forge": "铁匠 · 开山斧",
		"mother_middle": "中峰封印", "soul": "母亲残魂", "summit": "山顶封印",
		"portal_a": "A门", "portal_b": "B门",
	}
	return names.get(key, "")


func _nearby_landmark() -> String:
	for key in landmarks:
		if player.global_position.distance_to(landmarks[key]) < 115.0:
			return key
	return ""


func _try_portal_transfer() -> void:
	var key := _nearby_landmark()
	if key == "portal_a" or key == "portal_b":
		_transfer_portal(key)


func _transfer_portal(key: String) -> void:
	if portal_cooldown > 0.0:
		return
	var destination_key := "portal_b" if key == "portal_a" else "portal_a"
	player.global_position = landmarks[destination_key]
	active_region = "underworld" if destination_key == "portal_b" else "mountain"
	player.reset_air_jumps()
	player.controls_frozen = map_open or controls.settings_open
	var camera := player.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.position.x = 0.0
		camera.reset_smoothing()
	portal_cooldown = 0.8
	_pending_checkpoint_key = destination_key
	dialogue.text = "传送门 %s → %s" % ["A" if key == "portal_a" else "B", "B" if destination_key == "portal_b" else "A"]


func _on_interact() -> void:
	var previous_progress := [met_mother, has_bow, has_axe, saw_middle, has_soul, won]
	var key := _nearby_landmark()
	if key in ["portal_a", "portal_b"]:
		_transfer_portal(key)
		return
	match key:
		"mother_foot":
			met_mother = true
			dialogue.text = "母亲：先去东峰找后羿弓，再穿过西侧蓝门请铁匠铸开山斧。"
		"bow":
			if not met_mother:
				dialogue.text = "先回山脚与母亲交谈。"
			elif not has_bow:
				has_bow = true
				player.can_shoot = true
				bow_gate.queue_free()
				bow_gate = null
				dialogue.text = "取得后羿弓！西侧蓝色弓门已打开。"
			else:
				dialogue.text = "后羿弓已经在手中。"
		"forge":
			if not has_bow:
				dialogue.text = "先到东峰取得后羿弓，才能穿过蓝色弓门。"
			elif not has_axe:
				has_axe = true
				axe_gate.queue_free()
				axe_gate = null
				dialogue.text = "铁匠铸成开山斧！中央封墙已打开。"
			else:
				dialogue.text = "开山斧已经铸好。"
		"mother_middle":
			if has_axe:
				saw_middle = true
				dialogue.text = "母亲：残魂留在幽冥。用山脚的传送门 A 前往传送门 B。"
			else:
				dialogue.text = "需要开山斧打开中央封墙。"
		"soul":
			if saw_middle:
				has_soul = true
				dialogue.text = "找回母亲残魂！从传送门 B 返回山脚，再登上山顶。"
			else:
				dialogue.text = "先到中峰寻找母亲，再来幽冥。"
		"summit":
			if has_soul:
				won = true
				dialogue.text = "开山斧劈开华山，母亲的灵魂归位！本段试玩通关。"
			else:
				dialogue.text = "先从幽冥取回母亲残魂。"
		_:
			dialogue.text = "靠近发光地点后再按互动键。"
	_update_objective()
	if previous_progress != [met_mother, has_bow, has_axe, saw_middle, has_soul, won]:
		_pending_checkpoint_key = key
		_update_pending_checkpoint()


func _update_objective() -> void:
	var goal := "山脚：与母亲幻影交谈"
	var stage := 0
	if met_mother:
		goal = "向东登上东峰，取得后羿弓"
		stage = 1
	if has_bow:
		goal = "返回山脚，穿过西侧弓门找铁匠"
		stage = 2
	if has_axe:
		goal = "沿中央古道，打开封墙并登上中峰"
		stage = 3
	if saw_middle:
		goal = "回到山脚，按 %s 使用传送门 A 前往幽冥" % _prompt("move_up")
		stage = 4
	if has_soul:
		goal = "按 %s 从传送门 B 回山脚，再登上中央山顶" % _prompt("move_up")
		stage = 5
	if won:
		goal = "试玩通关；仍可自由探索全图"
		stage = 6
	objective.text = "目标：" + goal
	progress.text = "%d / 6   弓%s  斧%s" % [stage, "✓" if has_bow else "—", "✓" if has_axe else "—"]
	if map_goal_label != null:
		map_goal_label.text = objective.text
	queue_redraw()


func _on_target_destroyed() -> void:
	targets_destroyed += 1
	dialogue.text = "命中靶子！已击碎 %d 个靶子。" % targets_destroyed




func _hud_panel(parent: Node, at: Vector2, dimensions: Vector2, opacity: float) -> Panel:
	var panel := Panel.new()
	panel.position = at
	panel.size = dimensions
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.065, 0.085, opacity)
	style.corner_radius_top_left = 7
	style.corner_radius_top_right = 7
	style.corner_radius_bottom_left = 7
	style.corner_radius_bottom_right = 7
	style.border_color = Color(0.42, 0.55, 0.55, 0.26)
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


func _map_legend(parent: Node, at: Vector2, items: Array) -> void:
	var row := HBoxContainer.new()
	row.position = at
	row.add_theme_constant_override("separation", 13)
	parent.add_child(row)
	for item in items:
		var entry := HBoxContainer.new()
		entry.add_theme_constant_override("separation", 5)
		row.add_child(entry)
		var swatch := ColorRect.new()
		swatch.color = Color(item.color)
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		entry.add_child(swatch)
		var name_label := Label.new()
		name_label.text = item.text
		name_label.add_theme_font_size_override("font_size", 14)
		entry.add_child(name_label)


func _toggle_help() -> void:
	_help_pinned = not help_panel.visible
	_help_remaining = 0.0
	help_panel.visible = _help_pinned
	# A rebound mouse button must not make clicking help act in the world.
	player.suppress_gameplay_actions_once()
	_presentation_input_suppressed = true
	for action in ["jump", "interact", "shoot", "move_up"]:
		Input.action_release(action)


func _update_presentation(delta: float) -> void:
	var modal: bool = map_open or controls.settings_open
	var camera := player.get_node_or_null("Camera2D") as Camera2D
	if camera != null and not modal:
		var look_ahead := clampf(player.velocity.x * 0.22, -86.0, 86.0)
		camera.position.x = lerpf(camera.position.x, look_ahead, 1.0 - exp(-3.6 * delta))
	_help_remaining = maxf(0.0, _help_remaining - delta)
	help_panel.visible = (_help_pinned or _help_remaining > 0.0) and not modal
	help_button.visible = not modal
	hud_shortcuts.visible = not modal
	if dialogue.text != _last_dialogue:
		_last_dialogue = dialogue.text
		_dialogue_remaining = 8.0
	_dialogue_remaining = maxf(0.0, _dialogue_remaining - delta)
	dialogue_panel.visible = _dialogue_remaining > 0.0 and not modal
	var nearest_location := ""
	var nearest_distance := 720.0
	for location in MAP_DATA.REGION_LABELS:
		var distance: float = player.global_position.distance_to(location.position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_location = String(location.text)
	if nearest_location == "":
		_last_location = ""
	if nearest_location != "" and nearest_location != _last_location:
		_last_location = nearest_location
		location_label.text = nearest_location
		_location_remaining = 4.0
	_location_remaining = maxf(0.0, _location_remaining - delta)
	location_label.visible = _location_remaining > 0.0 and not modal
	for marker in get_tree().get_nodes_in_group("overview_landmarks"):
		var key := String(marker.get_meta("landmark_id"))
		var completed: bool = (key == "mother_foot" and met_mother) or (key == "bow" and has_bow) or (key == "forge" and has_axe) or (key == "mother_middle" and saw_middle) or (key == "soul" and has_soul) or (key == "summit" and won)
		if not key.begins_with("portal_"):
			marker.color = Color("49a77f") if completed else Color("f4d277")


func _update_pending_checkpoint() -> void:
	if _pending_checkpoint_key.is_empty() or map_open or controls.settings_open:
		return
	var key := _pending_checkpoint_key
	if not landmarks.has(key) or player.global_position.distance_to(landmarks[key]) > 115.0:
		_pending_checkpoint_key = ""
		return
	if _remember_checkpoint(key):
		_pending_checkpoint_key = ""


func _remember_checkpoint(key: String) -> bool:
	# Record only a position already occupied safely on real solid terrain.
	# A midair interaction is deferred until landing beside that same landmark.
	if player == null or not player.is_on_floor() or not landmarks.has(key):
		return false
	if player.global_position.distance_to(landmarks[key]) > 115.0:
		return false
	var region := "underworld" if key in ["soul", "portal_b"] else "mountain"
	if region != active_region:
		return false
	var solid_floor := false
	for index in player.get_slide_collision_count():
		var collision := player.get_slide_collision(index)
		var body := collision.get_collider() as Node
		if body != null and body.is_in_group("solid_terrain") and collision.get_position().distance_to(player.global_position) < 64.0 and collision.get_normal().dot(Vector2.UP) >= cos(player.floor_max_angle):
			solid_floor = true
			break
	if not solid_floor:
		return false
	# The foot origin is the tested ground contact; retain a tiny clearance on respawn.
	var safe_position := player.global_position + Vector2(0.0, -2.0)
	var previous: Vector2 = checkpoint_positions.get(region, Vector2(INF, INF))
	var changed: bool = checkpoint_names.get(region, "") != _landmark_name(key) or previous.distance_to(safe_position) > 24.0
	checkpoint_positions[region] = safe_position
	checkpoint_names[region] = _landmark_name(key)
	if changed:
		dialogue.text += "\n复归点：%s" % _landmark_name(key)
	return true
