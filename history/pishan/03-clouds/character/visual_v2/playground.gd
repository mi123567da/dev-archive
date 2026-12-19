extends Node2D
const FIXTURE := preload("res://character/visual_v2/demo_player.gd")
var player: CharacterBody2D

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("172426"))
	for pair in [["move_left",KEY_A],["move_right",KEY_D],["jump",KEY_SPACE],["shoot",KEY_J],["interact",KEY_E],["move_down",KEY_S]]:
		if not InputMap.has_action(pair[0]): InputMap.add_action(pair[0])
		var event := InputEventKey.new()
		event.physical_keycode = pair[1]
		InputMap.action_add_event(pair[0], event)
	_platform(Vector2(640,650),Vector2(1250,40),false)
	_platform(Vector2(1100,485),Vector2(30,300),true)
	_platform(Vector2(240,515),Vector2(200,24),false)
	player = CharacterBody2D.new()
	player.set_script(FIXTURE)
	player.position = Vector2(640,610)
	add_child(player)
	player.can_shoot = true
	var label := Label.new()
	label.text = "劈山 · 人物动作实机演示\nA / D 移动　空格 二段跳 / 蹬墙　J 射箭\nU 剑击姿势　I 斧击姿势　H 受击姿势　P 暂停 / 恢复\n靠右墙按 D 测试贴墙；剑斧和受击仅演示显示，不产生伤害。\nEsc 返回动作总览"
	label.position = Vector2(40,30)
	label.add_theme_font_size_override("font_size",23)
	add_child(label)
	if "--smoke-test" in OS.get_cmdline_user_args(): _smoke.call_deferred()

func _smoke() -> void:
	await _frames(30)
	var failures := 0
	if not player.is_on_floor(): failures += 1
	Input.action_press("shoot")
	var seen := {}
	for i in 60:
		await _frames(1)
		if player.hero_rig.sprite.animation == &"shoot": seen[player.hero_rig.sprite.frame] = true
	Input.action_release("shoot")
	if player.shots_fired < 6 or seen.size() != 4: failures += 1
	await _frames(20)
	player.hero_rig.play_action(&"hurt")
	player.controls_frozen = true
	var saved_time: float = player.hero_rig.get("_action_time")
	await _frames(12)
	if player.hero_rig.get("_action_time") != saved_time: failures += 1
	player.controls_frozen = false
	await _frames(4)
	if float(player.hero_rig.get("_action_time")) <= saved_time: failures += 1
	Input.action_press("move_left")
	await _frames(4)
	Input.action_release("move_left")
	if player.facing != -1 or player.visual.scale.x <= 0.0: failures += 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-playground="):
			await RenderingServer.frame_post_draw
			if get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--capture-playground=")) != OK: failures += 1
	print("PLAYGROUND_SMOKE checks=5 failures=%d shots=%d shoot_frames=%s" % [failures,player.shots_fired,str(seen.keys())])
	get_tree().quit(1 if failures else 0)

func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
		await get_tree().process_frame

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	match event.physical_keycode:
		KEY_U:
			if not player.controls_frozen: player.hero_rig.play_action(&"sword")
		KEY_I:
			if not player.controls_frozen: player.hero_rig.play_action(&"axe")
		KEY_H:
			if not player.controls_frozen: player.hero_rig.play_action(&"hurt")
		KEY_P: player.controls_frozen = not player.controls_frozen
		KEY_ESCAPE: get_tree().change_scene_to_file("res://character/visual_v2/preview.tscn")

func _platform(pos: Vector2, size: Vector2, wall: bool) -> void:
	var body := StaticBody2D.new()
	body.position = pos
	body.set_meta("wall_climbable",wall)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	body.add_child(shape)
	var art := Polygon2D.new()
	art.polygon = PackedVector2Array([-size/2.0,Vector2(size.x/2,-size.y/2),size/2.0,Vector2(-size.x/2,size.y/2)])
	art.color = Color("465e56")
	body.add_child(art)
	add_child(body)
