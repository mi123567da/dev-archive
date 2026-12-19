extends Node2D
## Optional combat trial. The host owns permanent state and calls enter/exit.

signal completed(world_state: Dictionary)
signal returned(world_position: Vector2)
signal player_damaged(health: int)
signal player_revived
signal shortcut_requested

const GUARDIAN_SCRIPT := preload("res://combat/trial_guardian.gd")
const FOOTHILL_ROAD_TEXTURE := preload("res://assets/map/mossy-cavern/variants/biomes/foothill/rock-edge.png")
const PLAYER_HEALTH := 3
const INVULNERABILITY_SECONDS := 0.9
const TELEGRAPH_SECONDS := 0.82
const ENEMY_SHOT_SPEED := 430.0

var player: CharacterBody2D
var controls: Node
var world_state: Dictionary = {}
var sword_room := false
var paused := false
var active := false
var trial_won := false
var failed := false
var guardian: StaticBody2D
var gate: StaticBody2D
var health := PLAYER_HEALTH
var revived := false
var invulnerability := 0.0
var attack_phase := 0.0
var _enemy_projectiles: Array[Dictionary] = []
var _saved_parent: Node
var _saved_position := Vector2.ZERO
var _saved_facing := 1
var _saved_map_processing := true
var _saved_can_shoot := false
var _saved_can_axe := false
var _saved_controls_frozen := false
var _saved_modulate := Color.WHITE
var _saved_camera_limits := PackedInt32Array()
var _saved_camera_zoom := Vector2.ONE
var _saved_camera_position := Vector2.ZERO
var _status: Label
var _hint: Label
var _hud: CanvasLayer
var _flash_elapsed := 0.0
var _flash_red := true
var _shortcut_exit := false
var _return_marker := Vector2(260.0, 653.0)

func _ready() -> void:
	_build_room()
	visible = false
	if is_instance_valid(_hud):
		_hud.visible = false
	set_physics_process(false)
	set_process(false)
	process_mode = Node.PROCESS_MODE_DISABLED # Hidden encounters must not leave physical gates/targets behind.

func set_controls(value: Node) -> void:
	if is_instance_valid(controls):
		if controls.bindings_changed.is_connected(_on_control_prompts_changed):
			controls.bindings_changed.disconnect(_on_control_prompts_changed)
		if controls.device_changed.is_connected(_on_control_prompts_changed):
			controls.device_changed.disconnect(_on_control_prompts_changed)
	controls = value
	if is_instance_valid(controls):
		controls.bindings_changed.connect(_on_control_prompts_changed)
		controls.device_changed.connect(_on_control_prompts_changed)
	_on_control_prompts_changed()

func _on_control_prompts_changed(_device: String = "") -> void:
	# Signals still reach this callback while the encounter is paused for settings.
	# Sword encounters share this subscription and provide their own hint text.
	if active:
		_update_hint()

func enter(target_player: CharacterBody2D, permanent_state: Dictionary, start_paused: bool = false) -> void:
	if active or not is_instance_valid(target_player):
		return
	process_mode = Node.PROCESS_MODE_INHERIT
	player = target_player
	if player.hero_rig.has_method("bind_damage_source"):
		player.hero_rig.bind_damage_source(self)
	world_state = permanent_state
	_saved_parent = player.get_parent()
	_saved_position = player.global_position
	_saved_facing = player.facing
	_saved_can_shoot = player.can_shoot
	_saved_can_axe = player.can_axe
	player.can_axe = false
	_saved_controls_frozen = player.controls_frozen
	_saved_modulate = player.modulate
	if _saved_parent.has_method("set_physics_process"):
		_saved_map_processing = _saved_parent.is_physics_processing()
		_saved_parent.set_physics_process(false)
	player.reparent(self, true)
	player.global_position = Vector2(250, 653)
	player.facing = 1
	player.reset_air_jumps()
	player.can_shoot = true
	if player.has_signal("bullet_fired") and not player.bullet_fired.is_connected(_on_bullet_fired):
		player.bullet_fired.connect(_on_bullet_fired)
	_save_and_set_room_camera()
	active = true
	visible = true
	if is_instance_valid(_hud):
		_hud.visible = true
	set_process(true)
	set_physics_process(true)
	_enemy_projectiles.clear()
	guardian.add_to_group("trial_guardian")
	if world_state.get("trial_cleared", false):
		trial_won = true
		failed = false
		guardian.hide()
		guardian.set_process(false)
		_set_guardian_collision(false)
		_open_gate()
		_status.text = "阵眼已破，捷径已开。可安全返回或再次挑战。"
	else:
		if is_instance_valid(gate):
			gate.show()
			gate.set_collision_layer_value(1, true)
		_start_trial_round()
	_update_hint()
	set_paused(start_paused)

func exit() -> void:
	if not active:
		return
	var return_position := _saved_position
	if player.hero_rig.has_method("bind_damage_source"):
		player.hero_rig.bind_damage_source(null)
	if player.has_signal("bullet_fired") and player.bullet_fired.is_connected(_on_bullet_fired):
		player.bullet_fired.disconnect(_on_bullet_fired)
	_clear_player_projectiles()
	for shot in _enemy_projectiles:
		if is_instance_valid(shot.node):
			shot.node.queue_free()
	_enemy_projectiles.clear()
	player.reparent(_saved_parent, true)
	player.global_position = return_position
	player.facing = _saved_facing
	player.reset_air_jumps()
	player.can_shoot = _saved_can_shoot
	player.can_axe = _saved_can_axe
	player.controls_frozen = _saved_controls_frozen
	player.modulate = _saved_modulate
	if _saved_parent.has_method("set_physics_process"):
		_saved_parent.set_physics_process(_saved_map_processing)
	_restore_camera()
	active = false
	visible = false
	if is_instance_valid(_hud):
		_hud.visible = false
	set_physics_process(false)
	set_process(false)
	process_mode = Node.PROCESS_MODE_DISABLED
	returned.emit(return_position)
	if _shortcut_exit:
		_shortcut_exit = false
		shortcut_requested.emit()

func exit_to_shortcut() -> void:
	if not active or not world_state.get("shortcut_open", false):
		return
	_shortcut_exit = true
	exit()

func set_paused(value: bool) -> void:
	paused = value
	if not active:
		return
	process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	player.controls_frozen = paused
	if not paused:
		player.suppress_gameplay_actions_once()

func _guardian_title() -> String:
	return "守山阵眼" if sword_room else "镇山阵眼"

func _start_trial_round() -> void:
	_clear_player_projectiles()
	if not is_instance_valid(gate):
		_build_gate()
	else:
		gate.show()
		gate.set_collision_layer_value(1, true)
	failed = false
	trial_won = false
	health = PLAYER_HEALTH
	revived = false
	invulnerability = 0.0
	_flash_elapsed = 0.0
	_flash_red = true
	attack_phase = 0.0
	guardian.reset_trial()
	guardian.set_process(true)
	guardian.set_physics_process(false)
	_status.text = "%s %d    生命 %d" % [_guardian_title(), guardian.health, health]
	_update_hint()

func _build_room() -> void:
	z_index = 50
	var background := preload("res://combat/trial_landscape.gd").new()
	background.sword_room = sword_room
	background.z_index = -10
	add_child(background)
	_add_platform(Vector2(440, 700), Vector2(900, 90))
	_add_platform(Vector2(-35, 450), Vector2(90, 580))
	_add_platform(Vector2(915, 320), Vector2(90, 400))
	_add_platform(Vector2(915, 740), Vector2(90, 40))
	guardian = GUARDIAN_SCRIPT.new()
	guardian.name = "镇山阵眼"
	guardian.position = Vector2(720, 610)
	guardian.destroyed.connect(_on_guardian_destroyed)
	add_child(guardian)
	_build_gate()
	var shrine := Sprite2D.new()
	shrine.texture = load("res://assets/hero_actions_v2/ink12/shrine.png")
	shrine.position = Vector2(170, 622)
	shrine.scale = Vector2.ONE * (116.0/432.0)
	add_child(shrine)
	_hud = CanvasLayer.new()
	_hud.name = "TrialHUD"
	_hud.layer = 60
	_hud.visible = false
	add_child(_hud)
	var panel := PanelContainer.new()
	panel.position = Vector2(24, 16)
	panel.custom_minimum_size = Vector2(650, 130)
	_hud.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)
	var title := Label.new()
	title.text = "试炼 · 镇山阵眼"
	title.add_theme_font_size_override("font_size", 23)
	title.add_theme_color_override("font_color", Color("e4d6b9"))
	box.add_child(title)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 20)
	_status.add_theme_color_override("font_color", Color("f4e7cc"))
	box.add_child(_status)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 15)
	_hint.add_theme_color_override("font_color", Color("b8c5c7"))
	box.add_child(_hint)
	_update_hint()

func _build_gate() -> void:
	gate = StaticBody2D.new()
	gate.name = "永久捷径门"
	gate.position = Vector2(850, 610)
	gate.collision_layer = 1
	var gate_shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(20, 130)
	gate_shape.shape = rect
	gate.add_child(gate_shape)
	var gate_visual := Polygon2D.new()
	gate_visual.polygon = PackedVector2Array([Vector2(-10,-65),Vector2(10,-65),Vector2(10,65),Vector2(-10,65)])
	gate_visual.color = Color("8e6149")
	gate.add_child(gate_visual)
	add_child(gate)

func _add_platform(at: Vector2, size: Vector2) -> void:
	var body := StaticBody2D.new()
	body.position = at
	body.collision_layer = 1
	var shape_node := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = size
	shape_node.shape = shape
	body.add_child(shape_node)
	var visual := Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-size.x * 0.5, -size.y * 0.5),
		Vector2(size.x * 0.5, -size.y * 0.5),
		Vector2(size.x * 0.5, size.y * 0.5),
		Vector2(-size.x * 0.5, size.y * 0.5)
	])
	if size.x >= size.y:
		var texture_height := float(FOOTHILL_ROAD_TEXTURE.get_height())
		var length_uv := size.x * texture_height / size.y
		visual.texture = FOOTHILL_ROAD_TEXTURE
		visual.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		visual.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		visual.uv = PackedVector2Array([
			Vector2.ZERO,
			Vector2(length_uv, 0),
			Vector2(length_uv, texture_height),
			Vector2(0, texture_height)
		])
		visual.modulate = Color("aebec5")
	else:
		# The outer boundaries are collision stops; keep their presentation subdued.
		visual.color = Color("26333a")
	body.add_child(visual)
	add_child(body)

func _physics_process(delta: float) -> void:
	if not active or paused:
		return
	invulnerability = maxf(0.0, invulnerability - delta)
	if invulnerability <= 0.0:
		player.modulate = _saved_modulate
	if not trial_won and not failed:
		attack_phase += delta
		if attack_phase < TELEGRAPH_SECONDS:
			_status.text = "%s %d    生命 %d%s    蓄力 %.1f" % [_guardian_title(), guardian.health, health, " · 宝莲灯已用" if revived else "", TELEGRAPH_SECONDS-attack_phase]
		else:
			_fire_enemy_bolt()
			attack_phase = 0.0
		_tick_enemy_projectiles(delta)
	if trial_won and world_state.get("shortcut_open", false) and player.position.x > 875:
		exit_to_shortcut()
		return
	if Input.is_action_just_pressed("interact"):
		if player.global_position.distance_to(_return_marker) < 110:
			exit()
		elif trial_won and player.global_position.distance_to(guardian.global_position) < 110:
			_start_trial_round()

func _process(delta: float) -> void:
	if not active or not is_instance_valid(player):
		return
	if invulnerability > 0.0:
		_flash_elapsed += delta
		if _flash_elapsed >= 0.12:
			_flash_elapsed = 0.0
			_flash_red = not _flash_red
			player.modulate = Color("ff7777") if _flash_red else _saved_modulate
	else:
		player.modulate = _saved_modulate

func _fire_enemy_bolt() -> void:
	if not is_instance_valid(player) or trial_won or failed:
		return
	var projectile := Area2D.new()
	projectile.name = "灵火弹"
	projectile.collision_layer = 0
	projectile.collision_mask = 1
	var shape_node := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 16
	shape_node.shape = shape
	projectile.add_child(shape_node)
	var glow := Polygon2D.new()
	glow.polygon = PackedVector2Array([Vector2(-15,0),Vector2(-8,-9),Vector2(6,-12),Vector2(15,0),Vector2(6,12),Vector2(-8,9)])
	glow.color = Color("e99862")
	projectile.add_child(glow)
	projectile.position = guardian.position + Vector2(-55, 12)
	var direction := signf(player.position.x - projectile.position.x)
	projectile.set_meta("direction", direction if direction != 0 else -1)
	add_child(projectile)
	_enemy_projectiles.append({"node": projectile})

func _tick_enemy_projectiles(delta: float) -> void:
	for index in range(_enemy_projectiles.size()-1, -1, -1):
		var projectile: Area2D = _enemy_projectiles[index].node
		if not is_instance_valid(projectile):
			_enemy_projectiles.remove_at(index)
			continue
		projectile.position.x += float(projectile.get_meta("direction")) * ENEMY_SHOT_SPEED * delta
		if absf(projectile.position.x - player.position.x) < 28 and absf(projectile.position.y - (player.position.y - 29)) < 30:
			_damage_player()
			projectile.queue_free()
			_enemy_projectiles.remove_at(index)
		elif projectile.position.x < -50 or projectile.position.x > 950:
			projectile.queue_free()
			_enemy_projectiles.remove_at(index)

func _damage_player() -> void:
	if invulnerability > 0.0 or not active or trial_won or failed:
		return
	health -= 1
	invulnerability = INVULNERABILITY_SECONDS
	_flash_elapsed = 0.0
	_flash_red = true
	player.modulate = Color("ff7777")
	player_damaged.emit(health)
	if health <= 0:
		if not revived:
			revived = true
			health = PLAYER_HEALTH
			player.global_position = _return_marker
			player.facing = 1
			player.reset_air_jumps()
			player_revived.emit()
			_status.text = "宝莲灯聚光，你已复生！"
		else:
			failed = true
			_status.text = "试炼失败，正在返回地图入口。"
			call_deferred("exit")

func _on_bullet_fired(bullet: Node2D) -> void:
	if bullet.get_parent() != self:
		bullet.reparent(self, true)

func _clear_player_projectiles() -> void:
	# Hidden encounters stop their children's timers. An arrow left here would
	# resume on re-entry and damage the next round without another attack.
	for child in get_children():
		if child.is_in_group("bullet") or child.is_in_group("w02_arrow_impact"):
			child.queue_free()

func _on_guardian_destroyed() -> void:
	world_state["trial_cleared"] = true
	world_state["shortcut_open"] = true
	trial_won = true
	attack_phase = 0.0
	for shot in _enemy_projectiles:
		if is_instance_valid(shot.node):
			shot.node.queue_free()
	_enemy_projectiles.clear()
	_open_gate()
	_status.text = "阵眼已破，永久捷径已开。"
	_update_hint()
	completed.emit(world_state)

func _open_gate() -> void:
	if is_instance_valid(gate):
		gate.queue_free()

func _save_and_set_room_camera() -> void:
	if not is_instance_valid(player) or not player.has_node("Camera2D"):
		return
	var camera := player.get_node("Camera2D") as Camera2D
	_saved_camera_limits = PackedInt32Array([camera.limit_left,camera.limit_top,camera.limit_right,camera.limit_bottom])
	_saved_camera_zoom = camera.zoom
	_saved_camera_position = camera.position
	camera.limit_left = -40
	camera.limit_top = 0
	camera.limit_right = 960
	camera.limit_bottom = 800
	camera.zoom = Vector2(1.3, 1.3)
	camera.position = Vector2(0, -140)
	camera.reset_smoothing()

func _restore_camera() -> void:
	if _saved_camera_limits.size() != 4 or not player.has_node("Camera2D"):
		return
	var camera := player.get_node("Camera2D") as Camera2D
	camera.limit_left = _saved_camera_limits[0]
	camera.limit_top = _saved_camera_limits[1]
	camera.limit_right = _saved_camera_limits[2]
	camera.limit_bottom = _saved_camera_limits[3]
	camera.zoom = _saved_camera_zoom
	camera.position = _saved_camera_position
	camera.reset_smoothing()

func _set_guardian_collision(enabled: bool) -> void:
	for child in guardian.get_children():
		if child is CollisionShape2D:
			child.set_deferred("disabled", not enabled)

func _prompt(action: String, fallback: String) -> String:
	if is_instance_valid(controls) and controls.has_method("prompt"):
		return String(controls.prompt(action))
	return fallback

func _update_hint() -> void:
	if not is_instance_valid(_hint):
		return
	var interact_prompt := _prompt("interact", "互动")
	var shoot_prompt := _prompt("shoot", "射击")
	if world_state.get("trial_cleared", false):
		_hint.text = "右门去中央古道 · 阵眼旁%s再战 · 左灯前%s返回" % [interact_prompt, interact_prompt]
	else:
		_hint.text = "按住 %s 蓄力，松手射箭 · 躲避灵火 · 宝莲灯可复生一次 · %s 返回" % [shoot_prompt, interact_prompt]
