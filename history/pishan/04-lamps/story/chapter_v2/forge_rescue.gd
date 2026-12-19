extends Node2D
## One playable slice of v3.5 P025–P026. Campaign integration is optional.
signal progress_changed(snapshot: Dictionary)
signal completed(result: Dictionary)
signal returned

const STATE := preload("res://story/chapter_v2/chapter_state.gd")
const STORE := preload("res://story/chapter_v2/chapter_store.gd")
const PLAYER := preload("res://sword/sword_player_adapter.gd")
const CONTROLS := preload("res://controls_manager.gd")
const TARGET := preload("res://story/chapter_v2/chapter_target.gd")
const DATA_PATH := "res://data/story_v2/forge_rescue.json"
const SKY := preload("res://assets/map/huashan-hd/mountain-sky.png")
const FAR := preload("res://assets/map/huashan-hd/mountain-far-bg.png")
const FORGE_YARD := preload("res://assets/map/west-forge/forge_yard.gd")
const GOLD := Color("edc47d")
const INK := Color("17252c")

@export var embedded_mode := false
@export var save_path := "res://story/chapter_v2/.local/chapter_progress.json"
var initial_snapshot: Dictionary = {}
var external_controls: Node
var state := STATE.new()
var data: Dictionary
var controls: Node
var player: CharacterBody2D
var camera: Camera2D
var gate: StaticBody2D
var sigil: StaticBody2D
var hud: CanvasLayer
var goal_label: Label
var progress_label: Label
var message_label: Label
var hint_label: Label
var save_label: Label
var meter := preload("res://story/chapter_v2/forge_rhythm.gd").new()
var title_panel: PanelContainer
var pause_button: Button
var save_retry: Button
var confirm: ConfirmationDialog
var started := false
var local_paused := false
var save_ok := true
var forge_phase := 0.0
var hammer_cooldown := 0.0
var flash := 0.0
var _target_id := ""
var evacuation := preload("res://story/chapter_v2/rescue/worker_evacuation.gd").new()

func _ready() -> void:
	if not embedded_mode:
		get_tree().auto_accept_quit = false
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if external_controls != null:
		controls = external_controls
	else:
		controls = CONTROLS.new()
		# Local testing never touches the player's shared controls.cfg.
		controls.settings_path = save_path.get_base_dir() + "/controls.cfg"
		add_child(controls)
	controls.modal_changed.connect(_on_settings_changed)
	_build_world()
	_build_ui()
	if embedded_mode:
		if not initial_snapshot.is_empty() and not state.restore(initial_snapshot):
			message_label.text = "章节记录无效，已回到本章入口。"
		_start(false)
	else:
		_show_title()
	_update_world()

func _build_world() -> void:
	var ground := StaticBody2D.new()
	ground.name = "ChapterFloor"
	var floor_shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(3000, 180)
	floor_shape.shape = rect
	floor_shape.position = Vector2(1500, 610)
	ground.add_child(floor_shape)
	add_child(ground)
	for x in [0, 3000]:
		var wall := StaticBody2D.new()
		var shape := CollisionShape2D.new()
		var wall_rect := RectangleShape2D.new()
		wall_rect.size = Vector2(40, 1400)
		shape.shape = wall_rect
		wall.position = Vector2(x, 200)
		wall.add_child(shape)
		add_child(wall)
	gate = StaticBody2D.new()
	gate.name = "DetentionGate"
	gate.position = Vector2(650, 350)
	var gate_collision := CollisionShape2D.new()
	var gate_rect := RectangleShape2D.new()
	gate_rect.size = Vector2(32, 340)
	gate_collision.shape = gate_rect
	gate.add_child(gate_collision)
	add_child(gate)
	sigil = TARGET.new()
	sigil.name = "BowSigil"
	sigil.position = anchor("sigil")
	var sigil_collision := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 24
	sigil_collision.shape = circle
	sigil.add_child(sigil_collision)
	sigil.struck.connect(func(): _act("break_seal"))
	add_child(sigil)
	player = PLAYER.new()
	player.name = "ChapterPlayer"
	player.can_shoot = true
	add_child(player)
	player.interact_requested.connect(_interact)
	camera = Camera2D.new()
	camera.position = Vector2(640, 310)
	add_child(camera)
	camera.make_current()
	# Labels follow local props; they are not map landmarks or shared navigation.
	for entry in [[330, "西峰工坊"], [925, "公冶衡 · 炉台"], [1450, "旧井 · 木料"], [1920, "镇水石门"], [2460, "斧纹岩"], [2780, "往中峰"]]:
		var label := Label.new()
		label.text = entry[1]
		label.position = Vector2(entry[0], 285)
		label.modulate = GOLD
		label.add_theme_font_size_override("font_size", 20)
		add_child(label)

func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("476063")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	return style

func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	return label

func _build_ui() -> void:
	hud = CanvasLayer.new()
	hud.layer = 30
	add_child(hud)
	var top := PanelContainer.new()
	top.position = Vector2(24, 20)
	top.size = Vector2(1232, 120)
	top.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.09, 0.12, 0.94)))
	hud.add_child(top)
	var box := VBoxContainer.new()
	top.add_child(box)
	box.add_theme_constant_override("separation", 5)
	box.add_child(_label("第一幕 / 西峰     铁与水", 25))
	goal_label = _label("", 23)
	goal_label.modulate = GOLD
	box.add_child(goal_label)
	progress_label = _label("", 16)
	box.add_child(progress_label)
	var bottom := PanelContainer.new()
	bottom.position = Vector2(24, 572)
	bottom.size = Vector2(1232, 126)
	bottom.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.08, 0.11, 0.96)))
	hud.add_child(bottom)
	var dialogue := VBoxContainer.new()
	dialogue.add_theme_constant_override("separation", 7)
	bottom.add_child(dialogue)
	hint_label = _label("", 20)
	hint_label.modulate = GOLD
	dialogue.add_child(hint_label)
	message_label = _label(String(data.opening), 20)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.custom_minimum_size = Vector2(1140, 55)
	dialogue.add_child(message_label)
	var help := _label("", 16)
	help.name = "Help"
	help.position = Vector2(34, 148)
	hud.add_child(help)
	hud.add_child(meter)
	pause_button = Button.new()
	pause_button.text = "暂停 / 保存"
	pause_button.position = Vector2(1100, 155)
	pause_button.pressed.connect(_toggle_pause)
	hud.add_child(pause_button)
	save_label = _label("", 15)
	save_label.position = Vector2(36, 544)
	hud.add_child(save_label)
	save_retry = Button.new()
	save_retry.position = Vector2(940, 536)
	save_retry.text = "重试保存"
	save_retry.pressed.connect(_save)
	save_retry.hide()
	hud.add_child(save_retry)
	confirm = ConfirmationDialog.new()
	confirm.title = "重新开始本章"
	confirm.dialog_text = "本章已有进度将被覆盖。其他旅程存档不受影响。"
	confirm.confirmed.connect(_new_game)
	add_child(confirm)

func _show_title() -> void:
	started = false
	player.controls_frozen = true
	title_panel = PanelContainer.new()
	title_panel.position = Vector2(300, 198)
	title_panel.size = Vector2(680, 345)
	title_panel.add_theme_stylebox_override("panel", _panel_style(Color("101f29")))
	hud.add_child(title_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 15)
	title_panel.add_child(box)
	box.add_child(_label("西峰 · 铁与水", 32))
	var intro := _label(String(data.opening), 20)
	intro.custom_minimum_size.x = 620
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(intro)
	var saved := STORE.read_progress(save_path)
	var continue_button := Button.new()
	continue_button.text = "继续本章" if not saved.get("recovered", false) else "从上一个有效记录继续"
	continue_button.disabled = not saved.ok
	continue_button.custom_minimum_size.y = 42
	continue_button.pressed.connect(func(): _start(true))
	box.add_child(continue_button)
	var new_button := Button.new()
	new_button.text = "从本章开头开始"
	new_button.custom_minimum_size.y = 42
	new_button.pressed.connect(func():
		if saved.ok:
			confirm.popup_centered()
		else:
			_new_game())
	box.add_child(new_button)
	if not saved.ok and saved.reason != "missing":
		box.add_child(_label("本章记录损坏，无法继续；可从本章开头重玩。", 17))
	if saved.ok:
		continue_button.grab_focus()
	else:
		new_button.grab_focus()
	player.position = Vector2(160, 518)

func _new_game() -> void:
	state = STATE.new()
	_start(false)

func _start(load_saved: bool) -> void:
	if load_saved:
		var saved := STORE.read_progress(save_path)
		if not saved.ok or not state.restore(saved.state):
			message_label.text = "没有可恢复的本章记录。"
			return
	started = true
	local_paused = false
	if is_instance_valid(title_panel):
		title_panel.queue_free()
	player.position = Vector2(float(data.safe_resume_x[state.stage]), 518)
	player.reset_air_jumps()
	player.controls_frozen = false
	player.suppress_gameplay_actions_once()
	message_label.text = String(data.ending) if state.stage == "completed" else String(data.opening) if state.stage == "sealed" else "已回到最近完成步骤附近的安全地面。上方显示接下来的目标。"
	_update_world()
	_save()

func _process(delta: float) -> void:
	var active: bool = started and not local_paused and not controls.settings_open
	if active:
		evacuation.advance(delta)
		forge_phase = fmod(forge_phase + delta * 0.55, 1.0)
		hammer_cooldown = maxf(0, hammer_cooldown - delta)
		flash = maxf(0, flash - delta)
		camera.position = Vector2(clampf(player.position.x + 140, 640, 2360), 310)
		if player.position.y > 720:
			player.position = Vector2(float(data.safe_resume_x[state.stage]), 518)
			player.reset_air_jumps()
			message_label.text = "回到本步骤的安全落脚处，章节进度保留。"
	_target_id = _nearby_target()
	meter.visible = active and state.stage == "forging" and _target_id == "forge" and player.is_on_floor()
	if meter.visible:
		meter.show_phase(forge_phase)
	var prompt := _prompt(_target_id) if active else "已暂停，进度已保留。" if started else "救出工人，先撑石门，再取铁芯。"
	hint_label.text = prompt
	var help := hud.get_node("Help") as Label
	help.text = "移动 %s / %s   双跳 %s   射箭 %s   互动 %s   操作设置 Esc / Start" % [controls.prompt("move_left"), controls.prompt("move_right"), controls.prompt("jump"), controls.prompt("shoot"), controls.prompt("interact")]
	queue_redraw()

func anchor(key: String) -> Vector2:
	var point: Array = data.anchors[key]
	return Vector2(point[0], point[1])

func _nearby_target() -> String:
	var keys: Array = []
	match state.stage:
		"sealed": keys = ["sigil"]
		"opened": keys = ["workers"]
		"rescued": keys = ["aliang"]
		"guided", "braced": keys = ["wedge"]
		"surveyed": keys = ["left", "right", "wedge"] if state.carrying else ["wood", "wedge", "left", "right"]
		"core_taken", "forging": keys = ["forge"]
		"axe_forged": keys = ["rock"]
		"completed": keys = ["exit", "rock"]
	var best := ""
	var distance := 105.0
	for key in keys:
		if key in state.supports:
			continue
		var next_distance := player.position.distance_to(anchor(key))
		if next_distance < distance:
			distance = next_distance
			best = key
	return best

func _prompt(key: String) -> String:
	var interaction: String = controls.prompt("interact")
	match key:
		"sigil": return "面向阵眼，按 %s 射箭。" % controls.prompt("shoot")
		"workers": return "%s  解开拘押门，救出工人" % interaction
		"aliang": return "%s  与阿梁交谈" % interaction
		"wood": return "%s  扛起木梁" % interaction
		"left", "right": return "%s  安装木梁" % interaction if state.carrying else "先去木料堆取一根木梁。"
		"wedge": return "%s  %s" % [interaction, "取下镇水铁楔" if state.stage == "braced" else "查看石缝与铁楔"]
		"forge": return "%s  %s" % [interaction, "白针向右走，进入金带时落锤" if state.stage == "forging" else "交付铁芯，开始铸斧"]
		"rock": return "%s  %s" % [interaction, "查看涌出的黑水" if state.stage == "completed" else "挥斧试劈斧纹岩"]
		"exit": return "%s  带斧前往中峰" % interaction
	return "沿石道前进，靠近目标时出现互动提示。"

func _interact() -> void:
	if not started or local_paused or controls.settings_open or not player.is_on_floor():
		return
	var key := _nearby_target()
	match key:
		"workers":
			if _act("free_workers").ok:
				evacuation.begin()
		"aliang": _act("follow_aliang")
		"wood": _act("take_beam")
		"left", "right": _act("install_beam", key)
		"wedge": _act("take_wedge" if state.stage in ["surveyed", "braced"] else "inspect_wedge")
		"forge":
			if state.stage == "core_taken":
				_act("start_forge")
			elif hammer_cooldown <= 0:
				var hit := meter.record_strike(forge_phase)
				if hit:
					hammer_cooldown = 0.45
				var result := _act("hammer", "hot" if hit else "cold")
				message_label.text = meter.feedback() + (String(result.message) if hit else "")
		"rock":
			if state.stage == "completed":
				message_label.text = String(data.ending)
			else:
				_act("test_axe")
		"exit":
			if _save():
				if embedded_mode:
					returned.emit()
				else:
					local_paused = true
					player.controls_frozen = true
					message_label.text = "本章结束，进度已保存。下一段是中峰主门；本交付到此为止。"
		"sigil": message_label.text = "阵眼在远处，用后羿弓射开它。"

func _act(action: String, argument: String = "") -> Dictionary:
	var result := state.act(action, argument)
	message_label.text = result.message
	if result.ok:
		flash = 0.3
		_update_world()
		_save()
		progress_changed.emit(state.snapshot())
		if state.stage == "completed":
			completed.emit(state.reward())
	return result

func _save() -> bool:
	if embedded_mode:
		save_label.text = "章节进度由旅程保存"
		return true
	save_ok = STORE.write_progress(save_path, state.snapshot())
	save_label.text = "本章进度已保存 · 可关闭后继续" if save_ok else "保存失败：本次进度尚未写入磁盘，请重试。"
	save_label.modulate = Color("9ac4ae") if save_ok else Color("ff8e79")
	save_retry.visible = not save_ok
	return save_ok

func _toggle_pause() -> void:
	if not started or controls.settings_open:
		return
	local_paused = not local_paused
	player.controls_frozen = local_paused
	pause_button.text = "继续本章" if local_paused else "暂停 / 保存"
	if local_paused:
		_save()
	else:
		pause_button.release_focus()
		player.suppress_gameplay_actions_once()

func _on_settings_changed(open: bool) -> void:
	player.controls_frozen = open or local_paused or not started
	if not open:
		player.suppress_gameplay_actions_once()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not embedded_mode:
		if not started or _save():
			get_tree().quit()

func _update_world() -> void:
	if not is_instance_valid(player):
		return
	var open := state.stage != "sealed"
	gate.get_child(0).set_deferred("disabled", open)
	sigil.get_child(0).set_deferred("disabled", open)
	sigil.active = not open
	player.can_shoot = not local_paused
	goal_label.text = String(data.goals[state.stage]).replace("{supports}", str(state.supports.size())).replace("{hits}", str(state.hammer_hits))
	var rank: int = STATE.STAGES.find(state.stage)
	progress_label.text = "工人 %s     石门支撑 %d/2     铁芯 %s     开山斧 %s" % ["已脱身" if rank >= 2 else "待解救", state.supports.size(), "已取得" if rank >= 6 else "未取得", "已铸成" if rank >= 8 else "未铸成"]
	queue_redraw()

func _draw() -> void:
	if data == null:
		return
	draw_texture_rect(SKY, Rect2(0, -400, 3000, 1100), false)
	draw_texture_rect(FAR, Rect2(0, -50, 3000, 600), false, Color(0.55, 0.65, 0.68))
	# A local, readable workshop cutaway. Shared map geometry is never imported.
	# Painted kiln brick, rammed earth, charcoal ash, old beams and bench metal.
	FORGE_YARD.draw(self)
	# Furnace, anvil and a stock of new array nails.
	draw_rect(Rect2(930, 388, 102, 132), Color("433d39"))
	draw_circle(Vector2(982, 455), 34, Color("d67c3d"))
	draw_circle(Vector2(982, 464), 22, Color("ffd88e"))
	draw_rect(Rect2(1060, 467, 75, 20), Color("b2ada0"))
	draw_rect(Rect2(1080, 485, 35, 35), Color("635a50"))
	for x in [1150, 1165, 1180]:
		draw_line(Vector2(x, 480), Vector2(x + 8, 520), Color("77888c"), 7)
	# Remote seal and the physical prison gate.
	if state.stage == "sealed":
		var point := anchor("sigil")
		draw_circle(point, 28, Color(0.2, 0.55, 0.62, 0.3))
		draw_arc(point, 23, 0, TAU, 40, GOLD, 3, true)
		draw_line(point - Vector2(14, 0), point + Vector2(14, 0), GOLD, 3)
		for x in range(635, 675, 10):
			draw_line(Vector2(x, 200), Vector2(x, 520), Color("52666b"), 6)
		draw_line(Vector2(650, 484), point, Color("6faaa3"), 2)
	# NPC silhouettes are deliberately local prototype art, identified by labels.
	var freed := STATE.STAGES.find(state.stage) >= 2
	_person(evacuation.foot_position(0, freed), Color("a79f85"), "公冶衡")
	_person(evacuation.foot_position(1, freed), Color("80a59c"), "阿梁")
	_person(evacuation.foot_position(2, freed), Color("80959d"), "工人")
	for x in [1510, 1535, 1560]:
		draw_line(Vector2(x - 25, 510), Vector2(x + 50, 472), Color("a58b66"), 13)
	# Stone gate visibly leaks before the wedge can be taken.
	draw_rect(Rect2(1940, 350, 140, 170), Color("4a5b60"))
	draw_line(Vector2(2006, 355), Vector2(2019, 520), Color("182c37"), 5)
	for index in 4:
		var y := 410 + index * 29
		draw_line(Vector2(2016, y), Vector2(2050 + index * 3, y + 20), Color("4a838a"), 3)
	if STATE.STAGES.find(state.stage) < 6:
		draw_colored_polygon(PackedVector2Array([Vector2(1985, 465), Vector2(2050, 465), Vector2(2015, 490)]), GOLD)
	for key in ["left", "right"]:
		var point := anchor(key)
		if key in state.supports:
			draw_line(point, Vector2(1960 if key == "left" else 2070, 390), Color("b59767"), 18, true)
		else:
			draw_arc(point - Vector2(0, 10), 25, PI, TAU, 20, Color(0.9, 0.8, 0.5, 0.7), 2, true)
	if state.stage != "completed":
		draw_colored_polygon(PackedVector2Array([Vector2(2470, 520), Vector2(2495, 425), Vector2(2550, 415), Vector2(2590, 520)]), Color("52646c"))
		draw_line(Vector2(2524, 430), Vector2(2524, 480), GOLD, 4)
		draw_arc(Vector2(2527, 437), 16, -1.5, 1.4, 14, GOLD, 6)
	else:
		draw_rect(Rect2(2475, 504, 110, 16), Color("303b40"))
		for index in 5:
			draw_arc(Vector2(2530, 518), 23 + index * 16, PI, TAU, 30, Color("233e46"), 7)
	if started and state.carrying:
		draw_line(player.position + Vector2(-34, -65), player.position + Vector2(45, -82), Color("c4a77e"), 12, true)
	if started and state.reward().has_axe:
		var point := player.position + Vector2(player.facing * 26, -28)
		draw_line(point + Vector2(0, 20), point - Vector2(0, 30), Color("b59a70"), 5)
		draw_arc(point - Vector2(0, 25), 14, -1.3, 1.3, 16, GOLD, 9, true)
	if flash > 0 and is_instance_valid(player):
		draw_arc(player.position - Vector2(0, 35), 60 * (1 - flash), -1, 1, 25, Color(1, 0.8, 0.4, flash * 3), 4, true)
	if started and not _target_id.is_empty():
		var point := anchor(_target_id) - Vector2(0, 100)
		draw_colored_polygon(PackedVector2Array([point + Vector2(-8, -5), point + Vector2(8, -5), point + Vector2(0, 5)]), GOLD)

func _person(point: Vector2, color: Color, caption: String) -> void:
	draw_circle(point - Vector2(0, 64), 9, color)
	draw_colored_polygon(PackedVector2Array([point + Vector2(-14, -51), point + Vector2(13, -51), point + Vector2(18, -17), point + Vector2(-17, -17)]), color.darkened(0.25))
	draw_line(point + Vector2(-8, -18), point + Vector2(-10, 0), color, 6)
	draw_line(point + Vector2(8, -18), point + Vector2(10, 0), color, 6)
	draw_string(ThemeDB.fallback_font, point + Vector2(-30, -84), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("d9dfd2"))
