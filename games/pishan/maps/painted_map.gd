extends Node2D
signal campaign_changed
signal checkpoint_changed
signal trial_prompt_changed
## The original image is presentation only; JSON is the only collision source.
const EXPLORATION_CAMERA := preload("res://maps/camera_east/east_exploration_camera.gd")
const PLAYER_SCRIPT := preload("res://sword/sword_player_adapter.gd")
const CONTROLS_SCRIPT := preload("res://controls_manager.gd")
const NAVIGATION_SCRIPT := preload("res://maps/painted_navigation.gd")
const SPLIT_SCRIPT := preload("res://maps/painted_split.gd")
const SAVE_SCRIPT := preload("res://maps/painted_save.gd")
const SWORD_ENCOUNTER := preload("res://combat/sword_encounter.gd")
const TRIAL_SCENE := preload("res://combat/trial_controller.tscn")
const HD_ART_SCRIPT := preload("res://maps/district_art_v2/district_art.gd")
const SCENE_PROPS_SCRIPT := preload("res://maps/painted_scene_props.gd")
const SHAN_MATERIALS := preload("res://maps/terrain_v2/shan_materials.gd")
var _shan_materials := SHAN_MATERIALS.new()
var _shan_face_sources: Dictionary = {}
const ROAD_TEXTURES := {
	"mountain": preload("res://assets/map/huashan-hd/path-strip.png"),
	"underworld": preload("res://assets/map/huashan-hd/path-strip.png")
}
const STONE_TEXTURES := {
	"mountain": preload("res://assets/map/huashan-hd/stone-fill.png"),
	"underworld": preload("res://assets/map/huashan-hd/stone-fill.png")
}
const DATA_PATH := "res://data/painted_collision.json"
const LANDMARK_NAMES := {"spawn":"山脚庭院", "bow":"东峰 · 后羿弓", "forge":"西侧炉庭 · 开山斧", "mother_mid":"中央古道", "summit":"月下山顶", "upper_portal":"山脚幽冥入口", "underworld_portal":"幽冥归途", "soul":"幽冥魂台"}
var central_split: Node2D
@onready var _summit_strike := preload("res://maps/summit_strike.gd").new()
var _summit_guide: Label
@onready var forge_path := preload("res://maps/forge_axe_path/forge_axe_path.gd").new()
var bow_bridge: Node2D
var map_data: Dictionary = {}
var collision_source_sha256 := ""
var map_scale := 7.5
var image_size := Vector2(1672, 941)
var player: CharacterBody2D
var camera: EXPLORATION_CAMERA
var controls: Node
var map_sprite: Sprite2D
var hd_art: Node2D
var scene_props: Node2D
var collision_overlay: Node2D
var overview: Node2D
var overview_overlay: Node2D
var overview_panel: Control
var overview_dot: Polygon2D
var objective: Label
var hint: Label
var shortcuts: Label
var progress: Label
var overview_destination: Label
var overview_route: Line2D
var overview_route_shadow: Line2D
var overview_markers: Dictionary = {}
@onready var _route_atlas := preload("res://maps/route_atlas.gd").new()
var navigation: RefCounted
var message: Label
var landmarks: Dictionary = {}
var bodies: Dictionary = {}
var visited: Dictionary = {}
var map_open := false
var debug_collision := false
var active_region := "mountain"
var checkpoint_positions: Dictionary = {}
var checkpoint_names: Dictionary = {}
var checkpoint_keys := {"mountain":"spawn", "underworld":"underworld_portal"}
var world_state: Dictionary = {}
var session_paused := false
var _east_lantern: Node2D
var sword_trial: Node2D
var sword_entry := Vector2.ZERO
var _active_encounter: Node2D
var trial: Node2D
var trial_active := false
var _trial_prompt := ""
var _prompt_landmark := ""
var _prompt_has_notice := false
var trial_entry := Vector2.ZERO
var recoveries := 0
var portal_transfers := 0
var portal_cooldown := 0.0
var has_bow := false
var has_axe := false
var has_soul := false
var won := false
var chapter_bridge: Node
var _message_remaining := 0.0

func _ready() -> void:
	var source_bytes := FileAccess.get_file_as_bytes(DATA_PATH)
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(source_bytes)
	collision_source_sha256 = hashing.finish().hex_encode()
	var parsed: Variant = JSON.parse_string(source_bytes.get_string_from_utf8())
	if not parsed is Dictionary:
		push_error("Painted map collision JSON is missing or invalid.")
		return
	map_data = parsed
	map_scale = float(map_data.get("scale", 7.5))
	navigation = NAVIGATION_SCRIPT.new(map_data, map_scale)
	var image_data: Dictionary = map_data.image
	image_size = Vector2(image_data.width, image_data.height)
	controls = CONTROLS_SCRIPT.new()
	controls.name = "ControlsManager"
	add_child(controls)
	controls.modal_changed.connect(_on_controls_modal_changed)
	controls.device_changed.connect(_on_controls_changed)
	controls.bindings_changed.connect(_on_controls_changed)
	_build_world()
	central_split = SPLIT_SCRIPT.new()
	central_split.name = "CentralSplit"
	add_child(central_split)
	central_split.configure(self)
	_shan_materials.paint_split(central_split)
	_shan_materials.add_recessed_faces(central_split)
	trial_entry = landmarks.spawn + Vector2(-260,0)
	scene_props = SCENE_PROPS_SCRIPT.new()
	scene_props.configure(self,landmarks,map_data,trial_entry)
	_east_lantern = get_node_or_null("EastLantern")
	_build_player()
	var accents := preload("res://character/visual_v2/motion_accents.gd").new()
	accents.name = "MotionAccents"
	player.add_child(accents)
	var cliff := preload("res://maps/terrain_v2/cliff_finish.gd").new()
	cliff.name = "CliffFinish"
	add_child(cliff)
	cliff.build(self)
	_summit_strike.configure(self)
	_summit_strike.completed.connect(_on_summit_strike_completed)
	_build_hud()
	bow_bridge = preload("res://maps/bow_bridge/bow_bridge.gd").new()
	bow_bridge.configure(self)
	forge_path.configure(self)
	central_split.build_overview(overview)
	_route_atlas.configure(self)
	_refresh_split_geometry()
	_build_trial()
	chapter_bridge = preload("res://story/chapter_v2/chapter_bridge.gd").new()
	add_child(chapter_bridge)
	chapter_bridge.bind_map(self)
	_refresh_prompts()

func _build_trial() -> void:
	trial = TRIAL_SCENE.instantiate()
	trial.name = "MountainTrial"
	add_child(trial)
	trial.set_controls(controls)
	trial.completed.connect(_on_trial_completed)
	trial.returned.connect(_on_trial_returned)
	trial.shortcut_requested.connect(_on_trial_shortcut)
	trial_entry = landmarks.spawn + Vector2(-260, 0)
	sword_trial = SWORD_ENCOUNTER.new()
	sword_trial.name = "SwordEncounter"
	add_child(sword_trial)
	sword_trial.set_controls(controls)
	sword_trial.completed.connect(_on_sword_completed)
	sword_trial.returned.connect(_on_trial_returned)
	sword_entry = landmarks.spawn + Vector2(260,-26)
	var marker := Line2D.new()
	marker.name = "SwordEncounterMarker"
	marker.position = sword_entry
	marker.points = PackedVector2Array([Vector2(0,-10),Vector2(0,-92),Vector2(-6,-81),Vector2(0,-92),Vector2(6,-81),Vector2(0,-92),Vector2(0,-35),Vector2(-14,-35),Vector2(14,-35)])
	marker.default_color = Color("ecd292")
	marker.width = 3.0
	add_child(marker)
	_label(self,"剑术切磋（可选）",sword_entry+Vector2(-72,-122),18)

func enter_sword_trial() -> void:
	if trial_active or session_paused or map_open or controls.settings_open:
		return
	camera.cancel_lantern_framing()
	_active_encounter = sword_trial
	trial_active = true
	get_node("PaintedMapHUD").hide()
	sword_trial.enter(player, world_state, false)
	player.suppress_gameplay_actions_once()

func _on_sword_completed(_local_state: Dictionary) -> void:
	if not sword_trial.trial_won:
		return
	world_state["sword_encounter_cleared"] = true
	campaign_changed.emit()

func enter_trial() -> void:
	if trial_active or session_paused or map_open or controls.settings_open:
		return
	if not has_bow:
		_say("先到东峰取得后羿弓，再来挑战镇山阵眼。")
		return
	camera.cancel_lantern_framing()
	_active_encounter = trial
	trial_active = true
	get_node("PaintedMapHUD").hide()
	trial.enter(player, world_state, false)
	player.suppress_gameplay_actions_once()

func _on_trial_completed(state: Dictionary) -> void:
	var central_was_open: bool = central_split.opened
	world_state = state.duplicate(true)
	world_state[SPLIT_SCRIPT.STATE_KEY] = central_was_open
	campaign_changed.emit()

func _on_trial_returned(_position: Vector2) -> void:
	var failed: bool = is_instance_valid(_active_encounter) and _active_encounter.failed
	var was_sword: bool = _active_encounter == sword_trial
	_active_encounter = null
	trial_active = false
	get_node("PaintedMapHUD").show()
	_update_pause()
	player.suppress_gameplay_actions_once()
	if failed:
		_say(("剑术切磋未通过，已返回入口。按 %s 可重试。" if was_sword else "试炼未通过，已返回入口。按 %s 可重试，跳跃可避开灵火。") % controls.prompt("interact"))

func _on_trial_shortcut() -> void:
	active_region = "mountain"
	player.global_position = landmark_position("mother_mid") - Vector2(0,2)
	player.reset_air_jumps()
	camera.reset_exploration_smoothing()
	checkpoint_keys.mountain = "mother_mid"
	checkpoint_positions.mountain = player.global_position
	checkpoint_names.mountain = LANDMARK_NAMES.mother_mid
	checkpoint_changed.emit()
	_say("镇山阵眼已破，经捷径抵达中央古道。")

func apply_campaign(data: Dictionary) -> void:
	_summit_strike.reset()
	_summit_guide.hide()
	if is_instance_valid(chapter_bridge) and chapter_bridge.active:
		chapter_bridge.leave()
	if trial_active and is_instance_valid(_active_encounter):
		_active_encounter.exit()
	var flags: Dictionary = data.get("progress", {})
	has_bow = bool(flags.get("has_bow", false))
	has_axe = bool(flags.get("has_axe", false))
	has_soul = bool(flags.get("has_soul", false))
	won = bool(flags.get("won", false))
	world_state = data.get("world_state", {}).duplicate(true)
	forge_path.restore_campaign()
	if is_instance_valid(_east_lantern):
		_east_lantern.restore_campaign()
	if is_instance_valid(bow_bridge):
		bow_bridge.restore_campaign()
	if not world_state.get("sword_encounter_cleared", false) is bool:
		world_state["sword_encounter_cleared"] = false
	var requested_open: Variant = world_state.get(SPLIT_SCRIPT.STATE_KEY, false)
	world_state[SPLIT_SCRIPT.STATE_KEY] = requested_open is bool and requested_open and won and has_bow and has_axe and has_soul
	central_split.set_open(world_state[SPLIT_SCRIPT.STATE_KEY])
	_refresh_split_geometry()
	var saved_keys: Dictionary = data.get("checkpoints", {})
	for region in SAVE_SCRIPT.REGION_LANDMARKS:
		var fallback := "spawn" if region == "mountain" else "underworld_portal"
		var key := String(saved_keys.get(region, fallback))
		if not SAVE_SCRIPT.REGION_LANDMARKS[region].has(key):
			key = fallback
		checkpoint_keys[region] = key
		checkpoint_positions[region] = landmark_position(key) - Vector2(0,2)
		checkpoint_names[region] = LANDMARK_NAMES[key]
	active_region = String(data.get("active_region", "mountain"))
	if not checkpoint_positions.has(active_region):
		active_region = "mountain"
	player.global_position = checkpoint_positions[active_region]
	player.can_shoot = has_bow
	player.can_axe = has_axe
	player.reset_air_jumps()
	player.suppress_gameplay_actions_once()
	camera.reset_exploration_smoothing()
	portal_cooldown = 0.8
	_message_remaining = 0.0
	visited.clear()
	set_map_open(false)
	_refresh_prompts()

func set_session_paused(value: bool) -> void:
	session_paused = value
	_update_pause()

func pixel_to_world(point: Variant) -> Vector2:
	return Vector2(float(point[0]), float(point[1])) * map_scale

func landmark_position(key: String) -> Vector2:
	return landmarks.get(key, Vector2.ZERO)

func _build_world() -> void:
	map_sprite = Sprite2D.new()
	map_sprite.name = "OriginalPaintedMap"
	map_sprite.texture = load(String(map_data.image.path))
	map_sprite.centered = false
	map_sprite.scale = Vector2.ONE * map_scale
	map_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	map_sprite.visible = false # The intact image is retained only for the overview.
	add_child(map_sprite)
	hd_art = HD_ART_SCRIPT.new()
	hd_art.name = "HDRegionalScenery"
	add_child(hd_art)
	collision_overlay = _make_collision_overlay()
	collision_overlay.name = "CollisionDebugOverlay"
	collision_overlay.visible = false
	collision_overlay.z_index = 20
	add_child(collision_overlay)
	for solid in map_data.get("solids", []):
		var body := StaticBody2D.new()
		body.name = String(solid.id)
		body.add_to_group("solid_terrain")
		body.add_to_group("walkable_platforms")
		for meta_key in ["id", "kind", "region", "wall_climbable", "one_way"]:
			body.set_meta(meta_key, solid.get(meta_key, false))
		body.set_meta("wall_climbable", bool(solid.get("wall_climbable", false)) and String(solid.get("kind", "")) != "bridge" and not bool(solid.get("one_way", false)))
		body.set_meta("platform_id", solid.id)
		body.set_meta("drop_through", String(solid.id).begins_with("repair_"))
		var surface := PackedVector2Array()
		for point in solid.get("surface", []):
			surface.append(pixel_to_world(point))
		body.set_meta("platform_points", surface)
		add_child(body)
		_shan_face_sources[String(solid.id)] = {"kind": String(solid.kind), "surface": surface}
		var polygons: Array = solid.get("collision_polygons", [solid.polygon])
		for index in polygons.size():
			var collision := CollisionPolygon2D.new()
			collision.name = "TracedSolidCollision_%02d" % index
			collision.polygon = _world_polygon(polygons[index])
			collision.one_way_collision = bool(solid.get("one_way",false))
			body.add_child(collision)
			if not String(solid.id).begins_with("repair_"):
				_add_terrain_skin(collision.polygon,String(solid.region),String(solid.id),index)
		if String(solid.id).begins_with("repair_"):
			_add_road_skin(surface, String(solid.region), String(solid.id))
		bodies[String(solid.id)] = body
	for key in map_data.landmarks:
		landmarks[key] = pixel_to_world(map_data.landmarks[key].pos)
		var marker := Node2D.new()
		marker.name = "Landmark_" + String(key)
		marker.position = landmarks[key]
		var glint := Polygon2D.new()
		glint.polygon = PackedVector2Array([Vector2(0,-96),Vector2(8,-84),Vector2(0,-72),Vector2(-8,-84)])
		glint.color = Color("dfbbff") if "portal" in String(key) or key == "soul" else Color("ffdb88")
		# This checkpoint is on the lower path, directly across a gap from the
		# eastbound switchback. A high beacon there reads as an airborne pickup.
		if key == "mother_mid":
			glint.visible = false
		marker.add_child(glint)
		add_child(marker)
	checkpoint_positions = {"mountain": landmarks.spawn - Vector2(0,2), "underworld": landmarks.underworld_portal - Vector2(0,2)}
	checkpoint_names = {"mountain":"山脚庭院", "underworld":"幽冥归途"}

func _add_terrain_skin(points: PackedVector2Array, region: String, solid_id: String, index: int) -> Polygon2D:
	if points.size() < 3:
		return null
	var rock := Polygon2D.new()
	rock.name = "TerrainSkin_%s_%d" % [solid_id,index]
	rock.polygon = points
	rock.texture = STONE_TEXTURES[region]
	rock.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	rock.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var uv := PackedVector2Array()
	for point in points:
		uv.append(point * 1.25)
	rock.uv = uv
	rock.modulate = Color("8596ae") if region == "mountain" else Color("a19ac9")
	_paint_mountain_face(rock, region, solid_id)
	rock.z_index = -2
	add_child(rock)
	return rock

func _paint_mountain_face(rock: Polygon2D, region: String, solid_id: String) -> void:
	if region != "mountain":
		return
	var id := solid_id.trim_prefix("split_")
	var source: Dictionary = _shan_face_sources[id]
	_shan_materials.paint_face(rock, id, source.kind, source.surface)

func _add_road_skin(surface: PackedVector2Array, region: String, solid_id: String) -> void:
	if surface.size() < 2:
		return
	var points := surface.duplicate()
	if points[0].x > points[-1].x:
		points.reverse()
	var texture: Texture2D = ROAD_TEXTURES[region]
	var depth := 72.0 if not solid_id.begins_with("repair_landing") else 54.0
	var surface_row := 28.0
	var pixel_scale := depth / (float(texture.get_height())-surface_row)
	var top_overhang := surface_row * pixel_scale
	var polygon := PackedVector2Array()
	var uv := PackedVector2Array()
	var distances: Array[float] = [points[0].x]
	for index in range(1,points.size()):
		distances.append(distances[-1]+points[index-1].distance_to(points[index]))
	for index in points.size():
		polygon.append(points[index]-Vector2(0,top_overhang))
		uv.append(Vector2(distances[index]/pixel_scale,0))
	for index in range(points.size()-1,-1,-1):
		polygon.append(points[index]+Vector2(0,depth))
		uv.append(Vector2(distances[index]/pixel_scale,texture.get_height()))
	var stone := Polygon2D.new()
	stone.name = "StoneSkin_" + solid_id
	stone.polygon = polygon
	stone.texture = texture
	stone.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	stone.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	stone.uv = uv
	stone.modulate = Color("d0d9df") if region == "mountain" else Color("aba0d9")
	if region == "mountain":
		_shan_materials.paint_road(stone, solid_id)
	add_child(stone)

func _world_polygon(points: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(pixel_to_world(point))
	return result
func _make_collision_overlay() -> Node2D:
	var overlay := Node2D.new()
	for solid in map_data.get("solids", []):
		var polygons: Array = solid.get("collision_polygons", [solid.polygon])
		for points in polygons:
			var pieces: Array[PackedVector2Array] = [_world_polygon(points)]
			if is_instance_valid(central_split) and central_split.opened:
				pieces = Geometry2D.clip_polygons(pieces[0], central_split.cut)
			for piece in pieces:
				var polygon := Polygon2D.new()
				polygon.polygon = piece
				polygon.color = Color(0.1,0.95,0.65,0.20) if solid.region == "mountain" else Color(0.8,0.3,1.0,0.22)
				overlay.add_child(polygon)
		# A clipped rock's original top trace can cross removed space. Its
		# translucent collision pieces already display the actual surviving fill.
		if not solid.has("collision_polygons") and not (is_instance_valid(central_split) and central_split.opened and not Geometry2D.intersect_polygons(_world_polygon(solid.polygon), central_split.cut).is_empty()):
			var line := Line2D.new()
			for point in solid.get("surface", []):
				line.add_point(pixel_to_world(point))
			line.default_color = Color("83ffcf")
			line.width = 5.0
			overlay.add_child(line)
	if is_instance_valid(central_split):
		var core_pieces: Array[PackedVector2Array] = [central_split.core]
		if central_split.opened:
			core_pieces = Geometry2D.clip_polygons(central_split.core, central_split.cut)
		core_pieces.append(_world_polygon(map_data.central_split.approach))
		for piece in core_pieces:
			var polygon := Polygon2D.new()
			polygon.polygon = piece
			polygon.color = Color(0.1,0.95,0.65,0.20)
			overlay.add_child(polygon)
	return overlay

func _refresh_split_geometry() -> void:
	for old in [collision_overlay, overview_overlay]:
		if not is_instance_valid(old):
			continue
		var container: Node = old.get_parent()
		container.remove_child(old)
		old.queue_free()
		var fresh := _make_collision_overlay()
		fresh.visible = debug_collision
		container.add_child(fresh)
		if old == collision_overlay:
			collision_overlay = fresh
			fresh.z_index = 20
		else:
			overview_overlay = fresh

func _build_player() -> void:
	player = PLAYER_SCRIPT.new()
	player.name = "Player"
	player.z_index = 5
	player.position = checkpoint_positions.mountain
	add_child(player)
	player.interact_requested.connect(_on_interact)
	camera = EXPLORATION_CAMERA.new()
	camera.name = "Camera2D"
	camera.zoom = Vector2.ONE * EXPLORATION_CAMERA.exploration_zoom(get_viewport_rect().size.x)
	camera.position = Vector2(0,-110)
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(image_size.x * map_scale)
	camera.limit_bottom = int(image_size.y * map_scale)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 7.0
	player.add_child(camera)
	camera.make_current()

func _label(parent: Node, text_value: String, at: Vector2, size_value: int) -> Label:
	var label := Label.new()
	label.text = text_value
	label.position = at
	label.add_theme_font_size_override("font_size",size_value)
	label.add_theme_color_override("font_color",Color("f7eddb"))
	label.add_theme_color_override("font_shadow_color",Color(0,0,0,0.9))
	label.add_theme_constant_override("shadow_offset_x",2)
	label.add_theme_constant_override("shadow_offset_y",2)
	parent.add_child(label)
	return label

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PaintedMapHUD"
	add_child(layer)
	# Wrap long, valid bindings and let the progress row follow their actual height.
	# Reserve the right edge for the session's journey button.
	var status_column := VBoxContainer.new()
	status_column.name = "JourneyStatus"
	status_column.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	status_column.offset_left = 24
	status_column.offset_top = 16
	status_column.offset_right = -140
	status_column.add_theme_constant_override("separation", 4)
	layer.add_child(status_column)
	objective = _label(status_column,"",Vector2.ZERO,22)
	shortcuts = _label(status_column,"",Vector2.ZERO,15)
	progress = _label(status_column,"",Vector2.ZERO,15)
	for label in [objective,shortcuts,progress]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	progress.add_theme_color_override("font_color",Color("b8c8cd"))
	hint = _label(layer,"",Vector2(24,650),21)
	message = _label(layer,"",Vector2(24,610),18)
	_summit_guide = _label(get_node("Landmark_summit"), "", Vector2(-218, -178), 15)
	_summit_guide.size = Vector2(436, 64)
	_summit_guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summit_guide.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_summit_guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summit_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summit_guide.add_theme_color_override("font_color", Color("ffebbb"))
	_summit_guide.add_theme_constant_override("outline_size", 4)
	_summit_guide.z_index = 6
	_summit_guide.hide()
	_build_overview(layer)

func _build_overview(layer: CanvasLayer) -> void:
	overview_panel = Control.new()
	overview_panel.name = "OriginalMapOverview"
	overview_panel.size = Vector2(1280, 720)
	overview_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overview_panel.visible = false
	layer.add_child(overview_panel)
	var backdrop := ColorRect.new()
	backdrop.color = Color("08151f")
	backdrop.size = overview_panel.size
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overview_panel.add_child(backdrop)
	overview_destination = _label(overview_panel, "", Vector2(614, 16), 22)
	overview_destination.size = Vector2(352, 48)
	overview_destination.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	overview_destination.add_theme_color_override("font_color", Color("ffdf99"))
	var fit := minf(1008.0 / image_size.x, 568.0 / image_size.y)
	overview = Node2D.new()
	overview.position = Vector2(24, 84)
	overview.scale = Vector2.ONE * fit / map_scale
	overview_panel.add_child(overview)
	var image_copy := Sprite2D.new()
	image_copy.texture = map_sprite.texture
	image_copy.centered = false
	image_copy.scale = Vector2.ONE * map_scale
	image_copy.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	image_copy.modulate = Color("bfd1dd")
	overview.add_child(image_copy)
	for solid in map_data.solids:
		if not String(solid.id).begins_with("repair_"): continue
		var route_stone := Polygon2D.new()
		route_stone.polygon = _world_polygon(solid.polygon)
		route_stone.color = Color(0.68, 0.83, 0.89, 0.18)
		overview.add_child(route_stone)
	overview_route_shadow = Line2D.new()
	overview_route_shadow.width = 7.5 / overview.scale.x
	overview_route_shadow.default_color = Color("16110ad9")
	overview_route = Line2D.new()
	overview_route.width = 3.6 / overview.scale.x
	overview_route.default_color = Color("e5a540")
	for line: Line2D in [overview_route_shadow, overview_route]:
		line.joint_mode = Line2D.LINE_JOINT_ROUND
		line.begin_cap_mode = Line2D.LINE_CAP_ROUND
		line.end_cap_mode = Line2D.LINE_CAP_ROUND
		line.antialiased = true
		line.z_index = 1
		overview.add_child(line)
	overview_overlay = _make_collision_overlay()
	overview_overlay.visible = false
	overview.add_child(overview_overlay)
	for key in landmarks:
		var dot := Polygon2D.new()
		dot.position = landmarks[key]
		dot.polygon = PackedVector2Array([Vector2(0,-106),Vector2(106,0),Vector2(0,106),Vector2(-106,0)])
		dot.color = Color("e7be77")
		dot.antialiased = true
		dot.z_index = 3
		overview.add_child(dot)
		overview_markers[key] = dot
	overview_dot = Polygon2D.new()
	overview_dot.polygon = PackedVector2Array([Vector2(0,-95),Vector2(73,66),Vector2(0,43),Vector2(-73,66)])
	overview_dot.color = Color("80ffff")
	overview_dot.antialiased = true
	overview_dot.z_index = 5
	overview.add_child(overview_dot)
	var close_hint := _label(overview_panel, "", Vector2(788, 664), 17)
	close_hint.name = "OverviewCloseHint"
	close_hint.size = Vector2(468, 48)
	close_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	close_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	close_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	close_hint.add_theme_color_override("font_color", Color("c7dce2"))

func current_destination() -> String:
	# Earlier completed journeys can still have a sealed central mountain.
	var journey_complete: bool = won and is_instance_valid(central_split) and central_split.opened
	return NAVIGATION_SCRIPT.destination(has_bow,has_axe,has_soul,journey_complete,active_region)

func _objective_text() -> String:
	# Use the same reachable destination as the overview, including portal legs.
	match current_destination():
		"bow":
			return "沿东侧桥与石阶上山，在东峰取得后羿弓"
		"forge":
			return "向西侧炉庭前进，取得开山斧"
		"upper_portal":
			return "回山脚幽冥入口，进入幽冥寻找母亲残魂"
		"soul":
			return "沿幽冥石道前往魂台，寻回母亲残魂"
		"underworld_portal":
			return "经幽冥归途返回华山，继续寻找弓与斧" if not has_bow or not has_axe else "经幽冥归途返回华山"
		"summit":
			if _summit_strike.visible:
				return "金光沿峰脊直贯山腹"
			if controls.prompt("axe_attack") == "未设置":
				return "沿中央古道登顶，在操作设置中绑定「斧重击」"
			return ("已救回母亲 · 回山顶站稳，按 %s 劈开中央山体" if won else "沿中央古道登顶，站稳后按 %s 挥斧劈山救母") % controls.prompt("axe_attack")
	return "中央已贯通 · 峰顶向左至裂隙，可乘幽冥气往返山脚"

func _steady_at_summit() -> bool:
	return (active_region == "mountain" and nearby_landmark() == "summit" and player.is_on_floor()
		and absf(player.global_position.y - landmark_position("summit").y) <= 32.0 and absf(player.velocity.x) <= 5.0)

func can_strike_summit() -> bool:
	return (not central_split.opened and has_bow and has_axe and has_soul and player.can_axe
		and not (session_paused or map_open or controls.settings_open or trial_active or player.controls_frozen)
		and _steady_at_summit())

func _summit_hint(directions := false) -> String:
	if central_split.opened:
		return "中央裂隙已开，按 %s 沿峰顶向左进入上口。" % controls.prompt("move_left")
	if _summit_strike.visible:
		return "裂纹正向左延伸。"
	if _summit_strike.is_physics_processing():
		return "站稳，斧锋即将落下。"
	var binding: String = controls.prompt("axe_attack")
	if binding == "未设置":
		return "在操作设置中绑定「斧重击」，站稳后向下劈山。"
	if not (has_bow and has_axe and has_soul):
		return "先去%s，集齐弓、斧和残魂，再回山顶按 %s 向下劈山。" % [LANDMARK_NAMES[current_destination()], binding]
	if player.is_on_floor() and player.global_position.y>landmark_position("summit").y+32.0:
		return "你在岩台下方。先按 %s 起跳，再按住 %s 刹住，落到上层。" % [controls.prompt("jump"),controls.prompt("move_down")]
	if not _steady_at_summit():
		return "在山顶岩台停稳，再按 %s 挥斧向下劈山。" % binding
	if directions:
		return "站稳按 %s 向下劈山，无需按方向键。" % binding
	if player.weapons_v2.cooldown > 0.0:
		return "等斧头收回，站稳再按 %s 劈山。" % binding
	return "按 %s 挥斧向下劈山。" % binding

func _refresh_summit_prompts() -> void:
	hint.text = _summit_hint()
	if _summit_guide.visible:
		message.text = _summit_hint(true)
		_summit_guide.text = message.text

func _on_summit_strike_completed() -> void:
	if central_split.opened:
		return
	won = true
	world_state[SPLIT_SCRIPT.STATE_KEY] = true
	central_split.set_open(true)
	_refresh_split_geometry()
	_say("中央山体已贯通。沿峰顶向左进入裂隙，乘幽冥气往返山脚。")
	campaign_changed.emit()

func _refresh_overview() -> void:
	var key := current_destination()
	var points := PackedVector2Array()
	if not key.is_empty():
		points = navigation.path_from(player.global_position, active_region, String(map_data.landmarks[key].surface_id))
	overview_dot.position = player.global_position
	overview_route.points = points
	overview_route_shadow.points = points
	overview_destination.text = "前往：%s" % LANDMARK_NAMES[key] if not key.is_empty() else "母亲已获救 · 可自由探索"
	for landmark_key in overview_markers:
		var obtained: bool = {"bow":has_bow,"forge":has_axe,"soul":has_soul,"summit":won}.get(landmark_key,false)
		overview_markers[landmark_key].color = Color("87d6b1") if obtained else Color("e7be77")
		overview_markers[landmark_key].scale = Vector2.ONE * (1.5 if landmark_key == key else 1.0)
	_route_atlas.refresh(key, points)

func _refresh_prompts() -> void:
	if not is_instance_valid(shortcuts):
		return
	shortcuts.text = "移动 %s / %s   双跳 %s   互动 %s   全图 %s   石阶下穿 %s＋%s" % [controls.prompt("move_left"),controls.prompt("move_right"),controls.prompt("jump"),controls.prompt("interact"),controls.prompt("map"),controls.prompt("move_down"),controls.prompt("jump")]
	shortcuts.text += "   挥剑 %s" % controls.prompt("sword")
	if has_bow:
		shortcuts.text += "   射箭 %s" % controls.prompt("shoot")
	if has_axe:
		shortcuts.text += "   斧重击 %s" % controls.prompt("axe_attack")
	shortcuts.text += "   暂停/设置 " + ("Start" if controls.active_device == "gamepad" else "Esc · 旅程 Tab")
	if is_instance_valid(overview_panel):
		overview_panel.get_node("OverviewCloseHint").text = ("%s 返回 · Start 操作设置" if controls.active_device == "gamepad" else "%s 返回 · Esc 操作设置") % controls.prompt("map")
		if map_open:
			_route_atlas.queue_redraw()

func _on_controls_changed(_device := "") -> void:
	_refresh_prompts()
	if is_instance_valid(hint) and nearby_landmark() == "summit":
		_refresh_summit_prompts()

func _on_controls_modal_changed(_open: bool) -> void:
	_update_pause()

func _update_pause() -> void:
	var paused: bool = map_open or controls.settings_open or session_paused
	if is_instance_valid(_east_lantern):
		_east_lantern.set_paused(paused)
	if is_instance_valid(player):
		player.controls_frozen = paused
		if trial_active and is_instance_valid(_active_encounter):
			_active_encounter.set_paused(paused)

func set_map_open(open: bool) -> void:
	map_open = open
	overview_panel.visible = open
	if open:
		_refresh_overview()
	for label in [objective,shortcuts,progress,hint,message]:
		label.visible = not open
	_update_pause()
	player.suppress_gameplay_actions_once()

func set_debug_collision(open: bool) -> void:
	debug_collision = open
	collision_overlay.visible = open
	overview_overlay.visible = open

func _input(event: InputEvent) -> void:
	if session_paused or trial_active:
		return
	if is_instance_valid(controls) and controls.settings_open:
		return
	if not is_instance_valid(player):
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_F2 or event.physical_keycode == KEY_F2):
		set_debug_collision(not debug_collision)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("map") and not event.is_echo() and not controls.settings_open:
		set_map_open(not map_open)
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if controls.consume_world_input_suppression():
		player.suppress_gameplay_actions_once()
		return # The closing menu's event must not reach world portal polling.
	if map_open or controls.settings_open or session_paused or trial_active:
		return
	if player.weapons_v2.selected != "axe" and Input.is_action_pressed("axe_attack") and can_strike_summit():
		player.weapons_v2.select_weapon("axe")
	central_split.drive_flow(delta)
	portal_cooldown = maxf(0.0,portal_cooldown-delta)
	if Input.is_action_just_pressed("move_up"):
		var key := nearby_landmark()
		if "portal" in key:
			_transfer_portal(key)
	var floor_body := standing_body()
	if floor_body != null:
		active_region = String(floor_body.get_meta("region","mountain"))
		var key := nearby_landmark()
		if not key.is_empty():
			visited[key] = true
			checkpoint_positions[active_region] = player.global_position - Vector2(0,2)
			checkpoint_names[active_region] = LANDMARK_NAMES.get(key,key)
			if checkpoint_keys.get(active_region, "") != key:
				checkpoint_keys[active_region] = key
				checkpoint_changed.emit()
	var limit_y := 600.0 * map_scale if active_region == "mountain" else image_size.y * map_scale + 80.0
	if player.position.y > limit_y or player.position.x < -80 or player.position.x > image_size.x * map_scale + 80:
		_recover()
	if not player.controls_frozen and camera.is_current():
		# Apply zoom before Camera2D's idle scroll update.
		camera.update_ridge_zoom(delta, player.position / map_scale, active_region == "mountain")

func _sync_backdrop() -> void:
	if not is_inside_tree() or trial_active or not camera.is_current():
		return
	# Resolve after camera smoothing, zoom and portal repositioning for this draw.
	var rect := get_viewport_rect()
	var screen_to_world := get_viewport().get_canvas_transform().affine_inverse()
	hd_art.set_region(active_region)
	hd_art.update_camera(screen_to_world * rect.get_center(), screen_to_world.basis_xform(rect.size))

# The trial can overlap a landmark that still offers the lotus shortcut.
func _sync_prompt(landmark: String, action: String) -> void:
	var notice := _message_remaining > 0.0
	if _trial_prompt == action and _prompt_landmark == landmark and _prompt_has_notice == notice:
		return
	_trial_prompt = action
	_prompt_landmark = landmark
	_prompt_has_notice = notice
	trial_prompt_changed.emit()

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if not trial_active:
		_sync_backdrop.call_deferred()
	if trial_active or session_paused:
		if trial_active:
			_sync_prompt("", "room")
		return
	_message_remaining = maxf(0.0,_message_remaining-delta)
	var landmark := nearby_landmark()
	var key := landmark
	if _summit_guide.visible and (key != "summit" or _message_remaining <= 0.0 or _summit_strike.is_physics_processing()):
		_summit_guide.hide()
		_message_remaining = 0.0
	message.visible = _message_remaining > 0 and not map_open
	if player.global_position.distance_to(trial_entry) < 115.0:
		hint.text = "%s 镇山阵眼试炼%s" % [controls.prompt("interact"), " · 已破封，可经捷径前往中央古道" if world_state.get("shortcut_open",false) else " · 取得弓后可挑战"]
		key = "trial"
	elif player.global_position.distance_to(sword_entry) < 115.0:
		hint.text = "%s 剑术切磋（可选）· %s 挥剑 · 不影响主线" % [controls.prompt("interact"),controls.prompt("sword")]
		key = "sword_trial"
	if not key.is_empty():
		if key in ["trial", "sword_trial"]:
			pass
		elif key == "summit":
			_refresh_summit_prompts()
		elif "portal" in key:
			hint.text = "%s  ·  %s / %s %s" % [LANDMARK_NAMES[key],controls.prompt("interact"),controls.prompt("move_up"),"进入幽冥" if key == "upper_portal" else "返回华山"]
		elif key == "forge" and has_axe and forge_path.stone.visible:
			hint.text = "炉庭右上方有斧纹试石 · 按 %s 劈出中峰近路，下方也有旧道" % controls.prompt("axe_attack")
		elif (key == "bow" and has_bow) or (key == "forge" and has_axe) or (key == "soul" and has_soul):
			hint.text = "此处物品已取得 · 按 %s 查看下一程路线" % controls.prompt("map")
		else:
			hint.text = "%s  ·  %s 互动" % [LANDMARK_NAMES.get(key,key),controls.prompt("interact")]
	else:
		var floor_body := standing_body()
		hint.text = "石道可从下方跳上；按 %s＋%s 下穿。按 %s 查看任务路线。" % [controls.prompt("move_down"),controls.prompt("jump"),controls.prompt("map")] if floor_body != null and floor_body.get_meta("drop_through",false) else "贴住岩壁，按向墙方向短暂停留；再按 %s 蹬墙" % controls.prompt("jump")
	if central_split.contains_player():
		hint.text = "幽冥气：%s 上浮 / %s 下降 · 松开悬浮 · 左右离开裂隙" % [controls.prompt("move_up"), controls.prompt("move_down")]
	elif key == "spawn" and not central_split.opened:
		hint.text = "中央山体尚未劈开；沿外侧石道曲折登顶。"
	if (key == "bow" or key.is_empty()) and is_instance_valid(bow_bridge):
		var bridge_hint: String = bow_bridge.hint_at(player.global_position)
		if not bridge_hint.is_empty():
			hint.text = bridge_hint
	var forge_hint := forge_path.hint_at(player.global_position)
	if not forge_hint.is_empty() and key != "forge":
		hint.text = forge_hint
	progress.text = "后羿弓 %s    开山斧 %s    母亲残魂 %s" % ["已取得" if has_bow else "未取得", "已取得" if has_axe else "未取得", "已寻回" if has_soul else "未寻回"]
	objective.text = _objective_text()
	var action := key
	if key == "summit":
		action = hint.text
	elif "portal" in key and portal_cooldown > 0.0:
		action = "cooldown"
	elif (key == "bow" and has_bow) or (key == "soul" and has_soul):
		action = "taken"
	_sync_prompt(landmark, action)
	if not map_open and not controls.settings_open:
		camera.position.x = lerpf(camera.position.x,player.velocity.x*0.22,1.0-exp(-3.6*delta))

func standing_body() -> StaticBody2D:
	if not player.is_on_floor():
		return null
	for index in range(player.get_slide_collision_count()-1,-1,-1):
		var collision := player.get_slide_collision(index)
		# A teleport leaves the previous move_and_slide cache until the next tick.
		if collision.get_normal().y < -0.6 and collision.get_position().distance_to(player.global_position) < 70.0 and collision.get_collider() is StaticBody2D:
			return collision.get_collider()
	# Floor snapping can keep a resting player grounded without a slide
	# collision in this tick. Query the actual support for checkpoint updates.
	var query := PhysicsRayQueryParameters2D.create(player.global_position-Vector2(0,6),player.global_position+Vector2(0,8),player.collision_mask,[player.get_rid()])
	var support := get_world_2d().direct_space_state.intersect_ray(query)
	if not support.is_empty() and support.collider is StaticBody2D:
		return support.collider
	return null

func nearby_landmark() -> String:
	var best := ""
	var distance := 155.0
	for key in landmarks:
		var candidate := player.global_position.distance_to(landmarks[key])
		if candidate < distance:
			distance = candidate
			best = key
	return best

func _on_interact() -> void:
	if map_open or controls.settings_open or session_paused or trial_active:
		return
	if player.global_position.distance_to(trial_entry) < 115.0:
		enter_trial.call_deferred()
		return
	if player.global_position.distance_to(sword_entry) < 115.0:
		enter_sword_trial.call_deferred()
		return
	var key := nearby_landmark()
	if key == "summit":
		_say(_summit_hint(true))
		_message_remaining = 2.6
		_summit_guide.text = message.text
		_summit_guide.show()
		return
	if "portal" in key:
		_transfer_portal(key)
		return
	if key.is_empty():
		return
	var previous := [has_bow,has_soul]
	match key:
		"bow":
			has_bow = true
			player.can_shoot = true
			_refresh_prompts()
			# Repeating interact should not replace an active tutorial.
			if not previous[0] or _message_remaining <= 0.0:
				_say("取得后羿弓；右键或 %s 蓄力，瞄准后松手。" % controls.prompt("shoot"))
		"forge":
			chapter_bridge.enter.call_deferred()
			return
		"soul":
			has_soul = true
			_say("寻回母亲残魂 · “沉香，娘看见灯了。”")
		_:
			_say("%s：沿画中的桥、石阶与岩台继续前进。" % LANDMARK_NAMES.get(key,key))
	if previous != [has_bow,has_soul]:
		campaign_changed.emit()

func return_to_landmark(key: String) -> void:
	active_region = "underworld" if key in ["underworld_portal", "soul"] else "mountain"
	player.global_position = landmark_position(key) - Vector2(0,2)
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	player.suppress_gameplay_actions_once()
	camera.reset_exploration_smoothing()
	portal_cooldown = 0.8
	checkpoint_keys[active_region] = key
	checkpoint_positions[active_region] = player.global_position
	checkpoint_names[active_region] = LANDMARK_NAMES[key]
	_say("循莲灯回到「%s」。" % LANDMARK_NAMES[key])

func _transfer_portal(key: String) -> void:
	if portal_cooldown > 0:
		return
	var destination := "underworld_portal" if key == "upper_portal" else "upper_portal"
	active_region = "underworld" if destination == "underworld_portal" else "mountain"
	player.global_position = landmarks[destination] - Vector2(0,2)
	player.reset_air_jumps()
	player.suppress_gameplay_actions_once()
	camera.reset_exploration_smoothing()
	portal_cooldown = 0.8
	portal_transfers += 1
	checkpoint_keys[active_region] = destination
	checkpoint_positions[active_region] = player.global_position
	checkpoint_names[active_region] = LANDMARK_NAMES[destination]
	checkpoint_changed.emit()
	_say("抵达「%s」。" % LANDMARK_NAMES[destination])

func _recover() -> void:
	player.global_position = checkpoint_positions[active_region]
	player.reset_air_jumps()
	camera.reset_exploration_smoothing()
	recoveries += 1
	_say("失足，返回「%s」。" % checkpoint_names[active_region])

func _say(text_value: String) -> void:
	_summit_guide.hide()
	message.text = text_value
	_message_remaining = 7.0







