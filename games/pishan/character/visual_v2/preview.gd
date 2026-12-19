extends Node2D
const ACTOR := preload("res://character/visual_v2/hero_actor_v2.gd")
var actors: Array[Node2D] = []
var time := 0.0
var tick := 0
var paused := false
var capture_dir := ""
var captured := 0
const NAMES := ["站立 · 原片", "行走 · 原片", "跑步 · 原片", "跳跃阶段 · 原片", "贴墙 · 新增", "射箭 · 新增", "剑击 · 新增", "斧击 · 新增", "受击 · 新增"]

func _ready() -> void:
	if "--playground" in OS.get_cmdline_user_args():
		set_physics_process(false)
		get_tree().change_scene_to_file.call_deferred("res://character/visual_v2/playground.tscn")
		return
	RenderingServer.set_default_clear_color(Color("172426"))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	_label("劈山 / 人物动作", Vector2(44, 16), 30, Color("efe7d4"))
	_label("原片动作保留；新增动作按同一角色参考制作。点击暂停、镜像，或打开实机演示。", Vector2(44, 57), 17, Color("a6bbb4"))
	_button("暂停 / 恢复", Vector2(888, 20), func(): paused = not paused)
	_button("左右镜像", Vector2(1016, 20), func():
		for actor in actors: actor.get_parent().scale.x *= -1.0)
	_button("实机演示", Vector2(1144, 20), func(): get_tree().change_scene_to_file("res://character/visual_v2/playground.tscn"))
	for i in NAMES.size():
		var col := i % 3
		var row := i / 3
		var x := 225.0 + col * 415.0
		var baseline := 245.0 + row * 200.0
		var floor_line := Line2D.new()
		floor_line.points = PackedVector2Array([Vector2(x-175.0,baseline),Vector2(x+175.0,baseline)])
		floor_line.default_color = Color("465e56")
		floor_line.width = 1.0
		add_child(floor_line)
		var holder := Node2D.new()
		holder.position = Vector2(x, baseline)
		holder.scale = Vector2(0.29,0.29)
		add_child(holder)
		var actor := ACTOR.new()
		holder.add_child(actor)
		actors.append(actor)
		_label(NAMES[i],Vector2(x-165.0,baseline+10.0),18,Color("e9d9b7"))
	_label("空中射箭/剑斧保留原腿部阶段；剑斧演示只播放姿势，伤害仍由战斗模块决定。",Vector2(44,695),15,Color("a6bbb4"))

func _physics_process(delta: float) -> void:
	if paused: return
	time += delta
	tick += 1
	actors[0].update_motion(true,0.0,0.0,false,delta)
	actors[1].update_motion(true,195.0,0.0,false,delta)
	actors[2].update_motion(true,390.0,0.0,false,delta)
	var jump_phase := fmod(time,1.6)
	actors[3].update_motion(jump_phase>1.2,160.0,-590.0+1000.0*jump_phase,false,delta)
	actors[4].update_motion(false,0.0,0.0 if fmod(time,1.8)<0.9 else 140.0,true,delta)
	for i in range(5,9):
		var action: StringName = [&"shoot",&"sword",&"axe",&"hurt"][i-5]
		if actors[i].get("_action") == &"": actors[i].play_action(action)
		actors[i].update_motion(true,0.0,0.0,false,delta)
	if capture_dir != "" and tick % 6 == 0:
		_capture.call_deferred()

func _capture() -> void:
	await RenderingServer.frame_post_draw
	var path := capture_dir.path_join("gallery_%03d.png" % captured)
	var err := get_viewport().get_texture().get_image().save_png(path)
	if err != OK:
		push_error("Preview capture failed: " + path)
		get_tree().quit(1)
		return
	captured += 1
	if captured >= 36:
		print("HERO_ACTIONS_PREVIEW_CAPTURE count=36 path=",capture_dir)
		get_tree().quit()

func _label(text: String, pos: Vector2, size: int, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",color)
	add_child(label)

func _button(text: String, pos: Vector2, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.position = pos
	button.pressed.connect(callback)
	add_child(button)
