extends Node2D
## Optional mountain-pass encounter; does not write trial_cleared or campaign won.

signal completed(world_state: Dictionary)
signal player_damaged(health: int)
signal round_finished(result: String)
signal exit_requested

const PLAYER := preload("res://sword/sword_player_adapter.gd")
const CONTROLS := preload("res://controls_manager.gd")
const ENEMY := preload("res://combat/encounters_v2/enemy.gd")
const SAVE := preload("res://maps/painted_save.gd")
const FIRST_WIN_KEY := "mountain_pass_v2_cleared"
const FLOOR_Y := 590.0
const MAX_HEALTH := 4
const BOLT_SPEED := 310.0

@export var save_path := "user://pishan_encounters_v2.json"
@export var auto_save := true
var world_state: Dictionary = {}
var player: CharacterBody2D
var controls: Node
var battlefield: Node2D
var enemies: Array[Node2D] = []
var projectiles: Array[Dictionary] = []
var state := "ready"
var wave := 0
var health := MAX_HEALTH
var invulnerability := 0.0
var paused := false
var save_success := true
var save_message := ""
var elapsed := 0.0
var warning_history: Array[String] = []
## A host can own persistence; return true only after the host's disk save succeeds.
var persist_callback: Callable
var _panel: PanelContainer
var _status: Label
var _hint: Label
var _result: Label
var _leave: Button
var controls_path := ""
var _q_reserved := false
var _back_reserved := false
var _retry: Button
var _save_retry: Button
var _campaign := {"progress": {"has_bow": true, "has_axe": false, "has_soul": false, "won": false}, "checkpoints": {"mountain": "spawn", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {}}

func _ready() -> void:
	# Launchers/tests supply a path inside their output folder; normal exports use user://.
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--encounter-save="):
			save_path = argument.trim_prefix("--encounter-save=")
	if auto_save:
		var saved := SAVE.read_save(save_path)
		if saved.ok:
			_campaign = saved.data
			world_state = _campaign.world_state.duplicate(true)
		elif saved.reason != "missing":
			save_message = "存档无法读取，首胜时将尝试重新保存。"
	battlefield = Node2D.new()
	battlefield.name = "Battlefield"
	add_child(battlefield)
	var camera := Camera2D.new()
	camera.name = "EncounterCamera"
	camera.position = Vector2(640,360)
	battlefield.add_child(camera)
	camera.make_current()
	_build_arena()
	player = PLAYER.new()
	player.name = "Player"
	player.collision_mask = 1
	player.position = Vector2(150,FLOOR_Y)
	battlefield.add_child(player)
	if player.hero_rig.has_method("bind_damage_source"):
		player.hero_rig.bind_damage_source(self)
	player.can_shoot = false
	player.controls_frozen = true
	controls = CONTROLS.new()
	controls.settings_path = controls_path if not controls_path.is_empty() else save_path.get_base_dir().path_join("encounters_v2_controls.cfg")
	add_child(controls)
	controls.modal_changed.connect(set_paused)
	_build_hud()
	controls.bindings_changed.connect(_refresh_shortcuts)
	controls.device_changed.connect(func(_device: String): _update_hud())
	_refresh_shortcuts()
	if world_state.get(FIRST_WIN_KEY, false):
		state = "cleared"
	_update_hud()

func _physics_process(delta: float) -> void:
	if paused:
		return
	if controls.consume_world_input_suppression():
		return
	if state in ["ready", "failed", "won", "cleared"]:
		if Input.is_action_just_pressed("interact"):
			retry()
		return
	if state != "fighting":
		return
	elapsed += delta
	invulnerability = maxf(0, invulnerability-delta)
	player.modulate = Color("ff9e86") if invulnerability > 0 and fmod(invulnerability,0.18) > 0.09 else Color.WHITE
	_tick_projectiles(delta)
	# Advancing is deferred out of the arrow physics callback by polling here.
	if state == "fighting" and not enemies.is_empty() and enemies.all(func(enemy): return enemy.health <= 0):
		if wave == 1:
			_spawn_wave(2)
		else:
			_finish("won")
	queue_redraw()

func set_paused(value: bool) -> void:
	paused = value
	battlefield.process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT
	player.controls_frozen = value or state != "fighting"
	if not value:
		player.suppress_gameplay_actions_once()
	_update_hud()

func _refresh_shortcuts() -> void:
	_q_reserved = false
	_back_reserved = false
	for action in controls.ACTIONS:
		for event in controls._keyboard_events[action]:
			if event is InputEventKey and (event.physical_keycode == KEY_Q or event.keycode == KEY_Q): _q_reserved = true
		if action == "map": continue
		for event in controls._joy_events[action]:
			if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_BACK: _back_reserved = true
	var bindings: PackedStringArray = []
	if not _q_reserved: bindings.append("Q")
	if not _back_reserved: bindings.append("手柄 Back")
	_leave.text = "离开挑战" + (" · " + " / ".join(bindings) if not bindings.is_empty() else "")
	_update_hud()

func _unhandled_input(event: InputEvent) -> void:
	if paused:
		return
	if not event.is_pressed() or event.is_echo(): return
	var keyboard: bool = not _q_reserved and event is InputEventKey and (event.physical_keycode == KEY_Q or event.keycode == KEY_Q)
	var pad: bool = not _back_reserved and event is InputEventJoypadButton and event.button_index == JOY_BUTTON_BACK
	if keyboard or pad:
		request_exit()
		get_viewport().set_input_as_handled()

func request_exit() -> void:
	if paused:
		return
	if state == "fighting":
		_finish("abandoned")
	if exit_requested.has_connections():
		exit_requested.emit()
	else:
		for enemy in enemies:
			enemy.queue_free()
		enemies.clear()
		state = "cleared" if world_state.get(FIRST_WIN_KEY,false) else "ready"
		_update_hud()

func retry() -> void:
	if paused or state == "fighting":
		return
	_clear_projectiles()
	_clear_arrows()
	for enemy in enemies:
		enemy.queue_free()
	enemies.clear()
	health = MAX_HEALTH
	invulnerability = 0
	elapsed = 0
	warning_history.clear()
	player.position = Vector2(150,FLOOR_Y)
	player.reset_air_jumps()
	player.modulate = Color.WHITE
	player.can_shoot = true
	player.controls_frozen = false
	player.fire_cooldown = 0
	player.suppress_gameplay_actions_once()
	state = "fighting"
	_spawn_wave(1)

func _spawn_wave(number: int) -> void:
	_clear_projectiles()
	_clear_arrows()
	for enemy in enemies:
		enemy.queue_free()
	enemies.clear()
	wave = number
	if wave == 1:
		_spawn_enemy("melee", Vector2(470,FLOOR_Y),3,280,430)
		_spawn_enemy("ranged", Vector2(890,FLOOR_Y),3,800,850)
	else:
		_spawn_enemy("guardian", Vector2(920,FLOOR_Y),16,900,1000)
		invulnerability = maxf(invulnerability, 1.0)
	_update_hud()

func _spawn_enemy(kind: String, at: Vector2, hp: int, leash: float, detection: float) -> void:
	var enemy := ENEMY.new()
	enemy.kind = kind
	enemy.name = kind.capitalize()
	enemy.position = at
	enemy.max_health = hp
	enemy.leash_radius = leash
	enemy.detection_range = detection
	enemy.target_player = player
	enemy.attack_requested.connect(_on_attack)
	enemy.warning_started.connect(func(pattern: String): warning_history.append(pattern))
	battlefield.add_child(enemy)
	enemies.append(enemy)

func _on_attack(kind: String, origin: Vector2, target: Vector2) -> void:
	if paused or state != "fighting":
		return
	if kind == "bolt":
		var node := Polygon2D.new()
		node.polygon = PackedVector2Array([Vector2(-12,0),Vector2(0,-9),Vector2(12,0),Vector2(0,9)])
		node.color = Color("ffb97c")
		node.position = origin
		battlefield.add_child(node)
		projectiles.append({"node": node, "velocity": origin.direction_to(target)*BOLT_SPEED, "life": 4.5})
	else:
		var area := Rect2(Vector2(target.x-105,FLOOR_Y-92),Vector2(210,92))
		if kind == "slash":
			area = Rect2(Vector2(minf(origin.x,target.x)-24,FLOOR_Y-82),Vector2(absf(origin.x-target.x)+48,82))
		if area.intersects(_player_rect()):
			_damage_player()

func _tick_projectiles(delta: float) -> void:
	for index in range(projectiles.size()-1,-1,-1):
		var shot: Dictionary = projectiles[index]
		var from: Vector2 = shot.node.position
		var to: Vector2 = from + shot.velocity * delta
		shot.life -= delta
		shot.node.position = to
		var hit := _segment_hits_rect(from,to,_player_rect().grow(9))
		if hit or shot.life <= 0 or to.x < 35 or to.x > 1245 or to.y > FLOOR_Y or to.y < 150:
			shot.node.queue_free()
			projectiles.remove_at(index)
			if hit:
				_damage_player()
				if state != "fighting":
					return

func _segment_hits_rect(from: Vector2, to: Vector2, rect: Rect2) -> bool:
	if rect.has_point(from) or rect.has_point(to):
		return true
	var corners := [rect.position, Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
	for index in 4:
		if Geometry2D.segment_intersects_segment(from,to,corners[index],corners[(index+1)%4]) != null:
			return true
	return false

func _player_rect() -> Rect2:
	return Rect2(player.position+Vector2(-15,-58),Vector2(30,58))

func _damage_player() -> void:
	if paused or state != "fighting" or invulnerability > 0:
		return
	health -= 1
	invulnerability = 1.0
	player_damaged.emit(health)
	if health <= 0:
		_finish("failed")
	else:
		_update_hud()

func _finish(result: String) -> void:
	if state != "fighting":
		return
	state = result
	player.can_shoot = false
	player.controls_frozen = true
	player.modulate = Color.WHITE
	for enemy in enemies:
		enemy.stop_combat()
	_clear_projectiles()
	_clear_arrows()
	if result == "won":
		var first := not bool(world_state.get(FIRST_WIN_KEY,false))
		world_state[FIRST_WIN_KEY] = true
		retry_save()
		if first:
			completed.emit(world_state.duplicate(true))
	round_finished.emit(result)
	_update_hud()
	queue_redraw()

func retry_save() -> void:
	if not world_state.get(FIRST_WIN_KEY,false):
		return
	if persist_callback.is_valid():
		save_success = persist_callback.call(world_state.duplicate(true)) == true
	elif auto_save:
		_campaign.world_state = world_state.duplicate(true)
		save_success = SAVE.write_save(_campaign,save_path)
	else:
		save_success = false
	save_message = "首胜已保存" if save_success else "首胜尚未写入磁盘，请重试保存。"
	_update_hud()

func _clear_projectiles() -> void:
	for shot in projectiles:
		shot.node.queue_free()
	projectiles.clear()

func _clear_arrows() -> void:
	for child in battlefield.get_children():
		if child.is_in_group("bullet") or child.is_in_group("w02_arrow_impact"):
			child.queue_free()

func _build_arena() -> void:
	var view := preload("res://combat/encounters_v2/pass_landscape.gd").new()
	view.z_index = -1
	battlefield.add_child(view)
	var floor_body := StaticBody2D.new()
	floor_body.position = Vector2(640,FLOOR_Y+42)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(1280,84)
	collision.shape = shape
	floor_body.add_child(collision)
	battlefield.add_child(floor_body)
	for x in [18,1262]:
		var wall := StaticBody2D.new()
		wall.position = Vector2(x,400)
		var wall_collision := CollisionShape2D.new()
		var wall_shape := RectangleShape2D.new()
		wall_shape.size = Vector2(24,400)
		wall_collision.shape = wall_shape
		wall.add_child(wall_collision)
		battlefield.add_child(wall)

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_panel = PanelContainer.new()
	var palette := preload("res://ui_v2/ui_theme.gd")
	_panel.theme = palette.create()
	_panel.position = Vector2(24,20)
	var edge := palette.panel(Color("081e2de6"),Color("bf9c5e"),0)
	edge.border_width_left = 3
	_panel.add_theme_stylebox_override("panel",edge)
	layer.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",5)
	_panel.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",28)
	box.add_child(row)
	var title := Label.new()
	title.text = "山隘守关"
	title.theme_type_variation = &"JourneyHeading"
	title.add_theme_font_size_override("font_size",26)
	row.add_child(title)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size",19)
	_status.add_theme_color_override("font_color",Color("afe7d9"))
	row.add_child(_status)
	_result = Label.new()
	_result.add_theme_font_size_override("font_size",19)
	_result.add_theme_color_override("font_color",Color("ffe3b5"))
	box.add_child(_result)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size",16)
	_hint.add_theme_color_override("font_color",Color("c0d3de"))
	box.add_child(_hint)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",12)
	box.add_child(actions)
	_retry = Button.new()
	_retry.pressed.connect(retry)
	actions.add_child(_retry)
	_save_retry = Button.new()
	_save_retry.text = "重试保存首胜"
	_save_retry.pressed.connect(retry_save)
	actions.add_child(_save_retry)
	_leave = Button.new()
	_leave.pressed.connect(request_exit)
	actions.add_child(_leave)
	for button: Button in [_retry,_save_retry,_leave]:
		button.add_theme_font_size_override("font_size",17)
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.focus_mode = Control.FOCUS_NONE
	get_viewport().size_changed.connect(_place_hud)
	_place_hud()

func _place_hud() -> void:
	var area := get_viewport_rect().size
	_panel.scale = Vector2.ONE * minf(1.35,minf(area.x/1280.0,area.y/720.0))

func _update_hud() -> void:
	if not is_instance_valid(_status):
		return
	var wave_label := "共两波" if wave == 0 else "第 %d / 2 波" % wave
	_status.text = "生命 %d / %d    %s%s" % [health,MAX_HEALTH,wave_label,"   已暂停" if paused else ""]
	_hint.text = "%s / %s 移动 · %s 跳跃 · 按住 %s 射箭 · %s 挥剑" % [controls.prompt("move_left"),controls.prompt("move_right"),controls.prompt("jump"),controls.prompt("shoot"),controls.prompt("sword")]
	if player.can_axe: _hint.text += " · %s 斧重击" % controls.prompt("axe_attack")
	_hint.text += "\nEsc / Start 设置并暂停"
	var intro := "越过巡山灵与射手，击败山隘守卫。\n看见金色预警，及时跳起或离开范围。"
	match state:
		"ready": _result.text = intro + "\n按 %s 开始。" % controls.prompt("interact")
		"cleared": _result.text = "已从存档恢复首胜，敌人停火。按 %s 可再战。" % controls.prompt("interact")
		"failed": _result.text = "挑战失败，敌人已停火。按 %s 重试。首胜记录会保留。" % controls.prompt("interact")
		"won": _result.text = "守关成功！%s · 按 %s 再战。" % [save_message,controls.prompt("interact")]
		_: _result.text = "清除巡逻兵与射手" if wave == 1 else "山隘守卫：灵火看瞄准线，落石离开黄框或起跳"
	_retry.text = "开始" if state == "ready" else ("重试" if state == "failed" else "再次挑战")
	_retry.visible = state != "fighting"
	_leave.disabled = paused
	_save_retry.disabled = paused
	_retry.disabled = paused
	_save_retry.visible = state == "won" and not save_success
	_panel.reset_size.call_deferred()

func _draw() -> void:
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy.state != "windup" or state != "fighting":
			continue
		var progress: float = clampf(enemy.state_time/enemy.warning_duration,0,1)
		if enemy.attack_kind == "bolt":
			draw_dashed_line(enemy.locked_origin,enemy.locked_target,Color("ffce89"),2,12)
			draw_circle(enemy.locked_target,22,Color("ffce89"),false,3)
		else:
			var area: Rect2 = enemy.warning_rect()
			draw_rect(area,Color(1,0.64,0.27,0.10+progress*0.25))
			draw_rect(area,Color("ffcc77"),false,3)
			draw_rect(Rect2(area.position.x,area.end.y-7,area.size.x*progress,7),Color("ffcc77"))
