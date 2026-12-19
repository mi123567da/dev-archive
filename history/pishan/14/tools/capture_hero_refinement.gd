extends SceneTree
const PLAYER := preload("res://player.gd")
const OUTPUT := "res://generatedpreviews/hero-refinement/"
var player: CharacterBody2D
var report: Array = []
var tag := "before"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		quit(1)
		return
	root.size = Vector2i(1280,720)
	if not OS.get_cmdline_user_args().is_empty():
		tag = OS.get_cmdline_user_args()[0]
	for action in ["move_left","move_right","move_up","move_down","jump","interact","shoot"]:
		if not InputMap.has_action(action): InputMap.add_action(action)
	var world := Node2D.new()
	root.add_child(world)
	var background := CanvasLayer.new()
	background.layer = -1
	world.add_child(background)
	var backdrop := ColorRect.new()
	backdrop.color = Color("17252d")
	backdrop.size = Vector2(1280,720)
	background.add_child(backdrop)
	var floor_body := StaticBody2D.new()
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(10000,40)
	collision.shape = shape
	floor_body.position = Vector2(0,20)
	floor_body.add_child(collision)
	world.add_child(floor_body)
	player = PLAYER.new()
	player.position = Vector2(0,-2)
	world.add_child(player)
	var camera := Camera2D.new()
	camera.zoom = Vector2(6,6)
	camera.position = Vector2(0,-45)
	player.add_child(camera)
	await _settle(36)
	await _capture("idle")
	Input.action_press("move_right")
	await _settle(10)
	await _capture("walk")
	Input.action_release("move_right")
	await _settle(12)
	Input.action_press("jump")
	await _settle(1)
	Input.action_release("jump")
	await _settle(7)
	await _capture("rise")
	await _settle(26)
	await _capture("fall")
	for frame in 100:
		await _settle(1)
		if player.is_on_floor(): break
	await _settle(2)
	await _capture("land")
	FileAccess.open(OUTPUT+tag+"-report.json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
	print("Hero preview: %s captures=%d" % [tag,report.size()])
	quit()

func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var error := root.get_texture().get_image().save_png(OUTPUT+tag+"-"+label+".png")
	assert(error == OK)
	var bounds := Rect2()
	var initialized := false
	var sprite: AnimatedSprite2D = player.hero_rig.sprite
	var texture: Texture2D = sprite.sprite_frames.get_frame_texture(sprite.animation,sprite.frame)
	var used: Rect2i = texture.get_image().get_used_rect()
	for unused in 1:
		for point in [used.position,used.end,used.position+Vector2i(used.size.x,0),used.position+Vector2i(0,used.size.y)]:
			var local: Vector2 = player.to_local(sprite.to_global(Vector2(point)))
			bounds = bounds.expand(local) if initialized else Rect2(local,Vector2.ZERO)
			initialized = true
	var data := {"stage":label,"grounded":player.is_on_floor(),"velocity":str(player.velocity),"motion":String(player.hero_rig.motion_state),"bounds":str(bounds)}
	report.append(data)
	print(JSON.stringify(data))

func _settle(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame
