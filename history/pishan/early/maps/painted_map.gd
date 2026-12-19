extends Node2D
signal campaign_changed
signal checkpoint_changed
## The original image is presentation only; JSON is the only collision source.
const PLAYER_SCRIPT := preload("res://player.gd")
const CONTROLS_SCRIPT := preload("res://controls_manager.gd")
const NAVIGATION_SCRIPT := preload("res://maps/painted_navigation.gd")
const SAVE_SCRIPT := preload("res://maps/painted_save.gd")
const TRIAL_SCENE := preload("res://combat/trial_controller.tscn")
const HD_ART_SCRIPT := preload("res://maps/painted_hd_art.gd")
const SCENE_PROPS_SCRIPT := preload("res://maps/painted_scene_props.gd")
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
var map_data: Dictionary = {}
var collision_source_sha256 := ""
var map_scale := 7.5
var image_size := Vector2(1672, 941)
var player: CharacterBody2D
var camera: Camera2D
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
var trial: Node2D
var trial_active := false
var trial_entry := Vector2.ZERO
var recoveries := 0
var portal_transfers := 0
var portal_cooldown := 0.0
var has_bow := false
var has_axe := false
var has_soul := false
var won := false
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
	trial_entry = landmarks.spawn + Vector2(-260,0)
	scene_props = SCENE_PROPS_SCRIPT.new()
	scene_props.configure(self,landmarks,map_data,trial_entry)
	_build_player()
	_build_hud()
	_build_trial()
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

func enter_trial() -> void:
	if trial_active or session_paused or map_open or controls.settings_open:
		return
	if not has_bow:
		_say("先到东峰取得后羿弓，再来挑战镇山阵眼。")
		return
	trial_active = true
	get_node("PaintedMapHUD").hide()
	trial.enter(player, world_state, false)
	player.suppress_gameplay_actions_once()

func _on_trial_completed(state: Dictionary) -> void:
	world_state = state.duplicate(true)
	campaign_changed.emit()

func _on_trial_returned(_position: Vector2) -> void:
	trial_active = false
	get_node("PaintedMapHUD").show()
	_update_pause()
	player.suppress_gameplay_actions_once()

func _on_trial_shortcut() -> void:
	active_region = "mountain"
	player.global_position = landmark_position("mother_mid") - Vector2(0,2)
	player.reset_air_jumps()
	camera.reset_smoothing()
	checkpoint_keys.mountain = "mother_mid"
	checkpoint_positions.mountain = player.global_position
	checkpoint_names.mountain = LANDMARK_NAMES.mother_mid
	checkpoint_changed.emit()
	_say("镇山阵眼已破，经捷径抵达中央古道。")

func apply_campaign(data: Dictionary) -> void:
	if trial_active:
		trial.exit()
	var flags: Dictionary = data.get("progress", {})
	has_bow = bool(flags.get("has_bow", false))
	has_axe = bool(flags.get("has_axe", false))
	has_soul = bool(flags.get("has_soul", false))
	won = bool(flags.get("won", false))
	world_state = data.get("world_state", {}).duplicate(true)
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
	player.reset_air_jumps()
	player.suppress_gameplay_actions_once()
	camera.reset_smoothing()
	portal_cooldown = 0.8
	_message_remaining = 0.0
	visited.clear()
	set_map_open(false)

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
		marker.add_child(glint)
		add_child(marker)
	checkpoint_positions = {"mountain": landmarks.spawn - Vector2(0,2), "underworld": landmarks.underworld_portal - Vector2(0,2)}
	checkpoint_names = {"mountain":"山脚庭院", "underworld":"幽冥归途"}

func _add_terrain_skin(points: PackedVector2Array, region: String, solid_id: String, index: int) -> void:
	if points.size() < 3:
		return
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
	rock.z_index = -2
	add_child(rock)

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
			var polygon := Polygon2D.new()
			polygon.polygon = _world_polygon(points)
			polygon.color = Color(0.1,0.95,0.65,0.20) if solid.region == "mountain" else Color(0.8,0.3,1.0,0.22)
			overlay.add_child(polygon)
		# A clipped rock's original top trace can cross removed space. Its
		# translucent collision pieces already display the actual surviving fill.
		if not solid.has("collision_polygons"):
			var line := Line2D.new()
			for point in solid.get("surface", []):
				line.add_point(pixel_to_world(point))
			line.default_color = Color("83ffcf")
			line.width = 5.0
			overlay.add_child(line)
	return overlay

func _build_player() -> void:
	player = PLAYER_SCRIPT.new()
	player.name = "Player"
	player.z_index = 5
	player.position = checkpoint_positions.mountain
	add_child(player)
	player.interact_requested.connect(_on_interact)
	camera = Camera2D.new()
	camera.name = "Camera2D"
	camera.zoom = Vector2(0.86,0.86)
	camera.position = Vector2(0,-140)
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
	objective = _label(layer,"",Vector2(24,16),22)
	shortcuts = _label(layer,"",Vector2(24,50),15)
	progress = _label(layer,"",Vector2(24,76),15)
	progress.add_theme_color_override("font_color",Color("b8c8cd"))
	hint = _label(layer,"",Vector2(24,650),21)
	message = _label(layer,"",Vector2(24,610),18)
	overview_panel = Control.new()
	overview_panel.name = "OriginalMapOverview"
	overview_panel.visible = false
	layer.add_child(overview_panel)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.015,0.025,0.05,0.97)
	backdrop.size = Vector2(1280,720)
	overview_panel.add_child(backdrop)
	_label(overview_panel,"月下华山 · 行路图",Vector2(24,16),23)
	overview_destination = _label(overview_panel,"",Vector2(340,22),18)
	var fit := minf(1216.0 / image_size.x, 590.0 / image_size.y)
	overview = Node2D.new()
	overview.position = Vector2((1280.0-image_size.x*fit)/2.0,68)
	overview.scale = Vector2.ONE * fit / map_scale
	overview_panel.add_child(overview)
	var image_copy := Sprite2D.new()
	image_copy.texture = map_sprite.texture
	image_copy.centered = false
	image_copy.scale = Vector2.ONE * map_scale
	overview.add_child(image_copy)
	for solid in map_data.solids:
		if not String(solid.id).begins_with("repair_"): continue
		var route_stone := Polygon2D.new()
		route_stone.polygon = _world_polygon(solid.polygon)
		route_stone.color = Color(0.67,0.71,0.70,0.50)
		overview.add_child(route_stone)
	overview_route_shadow = Line2D.new()
	overview_route_shadow.width = 76.0
	overview_route_shadow.default_color = Color(0.03,0.02,0.01,0.85)
	overview.add_child(overview_route_shadow)
	overview_route = Line2D.new()
	overview_route.width = 38.0
	overview_route.default_color = Color("f4ca77")
	overview.add_child(overview_route)
	overview_overlay = _make_collision_overlay()
	overview_overlay.visible = false
	overview.add_child(overview_overlay)
	for key in landmarks:
		var dot := Polygon2D.new()
		dot.position = landmarks[key]
		dot.polygon = PackedVector2Array([Vector2(-30,-30),Vector2(30,-30),Vector2(30,30),Vector2(-30,30)])
		dot.color = Color("e7be77")
		overview.add_child(dot)
		overview_markers[key] = dot
		var label_at: Vector2 = landmarks[key] + Vector2(70,-110)
		if key == "bow":
			label_at = landmarks[key] + Vector2(-1400,-210)
		elif key in ["spawn","underworld_portal"]:
			label_at.y += 150
		_label(overview,String(LANDMARK_NAMES.get(key,key)),label_at,145)
	overview_dot = Polygon2D.new()
	overview_dot.polygon = PackedVector2Array([Vector2(0,-65),Vector2(50,0),Vector2(0,65),Vector2(-50,0)])
	overview_dot.color = Color("80ffff")
	overview.add_child(overview_dot)
	_label(overview_panel,"金线：当前任务路线   青色：你的位置   绿色：已取得物品   传送门处需互动",Vector2(24,665),16)
	_label(overview_panel,"",Vector2(24,692),13).name = "OverviewCloseHint"

func current_destination() -> String:
	return NAVIGATION_SCRIPT.destination(has_bow,has_axe,has_soul,won,active_region)

func _refresh_overview() -> void:
	var key := current_destination()
	var points := PackedVector2Array()
	if not key.is_empty():
		points = navigation.path_from(player.global_position, active_region, String(map_data.landmarks[key].surface_id))
	overview_route.points = points
	overview_route_shadow.points = points
	overview_destination.text = "前往：%s" % LANDMARK_NAMES[key] if not key.is_empty() else "母亲已获救 · 可自由探索"
	for landmark_key in overview_markers:
		var obtained: bool = {"bow":has_bow,"forge":has_axe,"soul":has_soul,"summit":won}.get(landmark_key,false)
		overview_markers[landmark_key].color = Color("87d6b1") if obtained else Color("e7be77")
		overview_markers[landmark_key].scale = Vector2.ONE * (1.5 if landmark_key == key else 1.0)

func _refresh_prompts() -> void:
	if not is_instance_valid(shortcuts):
		return
	shortcuts.text = "移动 %s / %s   双跳 %s   互动 %s   全图 %s   石阶下穿 %s＋%s" % [controls.prompt("move_left"),controls.prompt("move_right"),controls.prompt("jump"),controls.prompt("interact"),controls.prompt("map"),controls.prompt("move_down"),controls.prompt("jump")]
	if is_instance_valid(overview_panel):
		overview_panel.get_node("OverviewCloseHint").text = "按 %s 返回游戏；按 Esc 打开操作设置。" % controls.prompt("map")

func _on_controls_changed(_device := "") -> void:
	_refresh_prompts()

func _on_controls_modal_changed(_open: bool) -> void:
	_update_pause()

func _update_pause() -> void:
	if is_instance_valid(player):
		var paused: bool = map_open or controls.settings_open or session_paused
		player.controls_frozen = paused
		if trial_active:
			trial.set_paused(paused)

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

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if not trial_active and is_instance_valid(hd_art):
		hd_art.set_region(active_region)
		hd_art.update_camera(camera.get_screen_center_position(),get_viewport_rect().size / camera.zoom)
	if trial_active or session_paused:
		return
	overview_dot.position = player.global_position
	_message_remaining = maxf(0.0,_message_remaining-delta)
	message.visible = _message_remaining > 0 and not map_open
	var key := nearby_landmark()
	if player.global_position.distance_to(trial_entry) < 115.0:
		hint.text = "%s 镇山阵眼试炼%s" % [controls.prompt("interact"), " · 已破封，可经捷径前往中央古道" if world_state.get("shortcut_open",false) else " · 取得弓后可挑战"]
		key = "trial"
	if not key.is_empty():
		if key == "trial":
			pass
		elif "portal" in key:
			hint.text = "%s  ·  %s / %s %s" % [LANDMARK_NAMES[key],controls.prompt("interact"),controls.prompt("move_up"),"进入幽冥" if key == "upper_portal" else "返回华山"]
		elif (key == "bow" and has_bow) or (key == "forge" and has_axe) or (key == "soul" and has_soul):
			hint.text = "此处物品已取得 · 按 %s 查看下一程路线" % controls.prompt("map")
		else:
			hint.text = "%s  ·  %s 互动" % [LANDMARK_NAMES.get(key,key),controls.prompt("interact")]
	else:
		var floor_body := standing_body()
		hint.text = "石道可从下方跳上；按 %s＋%s 下穿。按 %s 查看任务路线。" % [controls.prompt("move_down"),controls.prompt("jump"),controls.prompt("map")] if floor_body != null and floor_body.get_meta("drop_through",false) else "贴住岩壁，按向墙方向短暂停留；再按 %s 蹬墙" % controls.prompt("jump")
	progress.text = "后羿弓 %s    开山斧 %s    母亲残魂 %s" % ["已取得" if has_bow else "未取得", "已取得" if has_axe else "未取得", "已寻回" if has_soul else "未寻回"]
	if won:
		objective.text = "已在月下山顶救回母亲 · 可继续探索华山与幽冥"
	elif current_destination() == "underworld_portal":
		objective.text = "经幽冥归途返回华山，沿中央古道登顶救母" if has_soul else "经幽冥归途返回华山，继续寻找弓与斧"
	elif not has_bow:
		objective.text = "沿东侧桥与石阶上山，在东峰取得后羿弓"
	elif not has_axe:
		objective.text = "向西侧炉庭前进，取得开山斧"
	elif not has_soul:
		objective.text = "回山脚幽冥入口，在下层魂台寻回母亲残魂"
	else:
		objective.text = "经幽冥归途返回华山，沿中央古道登顶救母"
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
	var previous := [has_bow,has_axe,has_soul,won]
	var key := nearby_landmark()
	if "portal" in key:
		_transfer_portal(key)
		return
	if key.is_empty():
		return
	match key:
		"bow":
			has_bow = true
			player.can_shoot = true
			_say("取得后羿弓；按住 %s 可射箭。" % controls.prompt("shoot"))
		"forge":
			has_axe = true
			_say("在炉庭取得开山斧。")
		"soul":
			has_soul = true
			_say("寻回母亲残魂，经幽冥归途返回山脚。")
		"summit":
			won = has_axe and has_soul
			_say("母亲已获救。" if won else "需要开山斧与母亲残魂，才能劈山救母。")
		_:
			_say("%s：沿画中的桥、石阶与岩台继续前进。" % LANDMARK_NAMES.get(key,key))
	if previous != [has_bow,has_axe,has_soul,won]:
		campaign_changed.emit()

func _transfer_portal(key: String) -> void:
	if portal_cooldown > 0:
		return
	var destination := "underworld_portal" if key == "upper_portal" else "upper_portal"
	active_region = "underworld" if destination == "underworld_portal" else "mountain"
	player.global_position = landmarks[destination] - Vector2(0,2)
	player.reset_air_jumps()
	player.suppress_gameplay_actions_once()
	camera.reset_smoothing()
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
	camera.reset_smoothing()
	recoveries += 1
	_say("失足，返回「%s」。" % checkpoint_names[active_region])

func _say(text_value: String) -> void:
	message.text = text_value
	_message_remaining = 7.0







