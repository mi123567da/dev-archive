extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const OUTPUT_DIR := "res://generatedpreviews/角色移动"
var report: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var map := MAIN_SCENE.instantiate() as Node2D
	root.add_child(map)
	var player := map.get("player") as CharacterBody2D
	var camera := player.get_node("Camera2D") as Camera2D
	camera.position_smoothing_enabled = false
	for frame in 90:
		await _settle(1)
		if player.is_on_floor():
			break
	await _settle(3)
	await _shot("01-地图待机", player)
	camera.zoom = Vector2(2, 2)
	await _settle(3)
	await _shot("02-角色待机近景", player)
	Input.action_press(&"move_right")
	await _settle(8)
	await _shot("03-向右移动", player)
	await _settle(12)
	await _shot("04-向右另一迈步姿势", player)
	Input.action_release(&"move_right")
	Input.action_press(&"move_left")
	await _settle(8)
	await _shot("05-向左移动", player)
	Input.action_release(&"move_left")
	await _settle(3)
	await _shot("06-松键待机", player)
	Input.action_press(&"move_right")
	await _settle(5)
	player.set("controls_frozen", true)
	await _settle(10)
	await _shot("07-暂停保持步态", player)
	player.set("controls_frozen", false)
	Input.action_press(&"jump")
	await _settle(1)
	Input.action_release(&"jump")
	await _settle(8)
	await _shot("08-跳跃", player)
	Input.action_release(&"move_right")
	var file := FileAccess.open(OUTPUT_DIR + "/运动诊断.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	map.queue_free()
	await _settle(2)
	print("PASS: captured actual map player movement and native rig bounds in " + ProjectSettings.globalize_path(OUTPUT_DIR))
	quit()


func _shot(label: String, player: CharacterBody2D) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := OUTPUT_DIR + "/" + label + ".png"
	var error := image.save_png(path)
	assert(error == OK, "Screenshot could not be saved")
	var rig := player.get("hero_rig") as Node2D
	var animation := rig.get_node("AnimationPlayer") as AnimationPlayer
	var bounds := _visual_alpha_bounds(player, rig)
	var stage := {"stage": label, "position": [player.position.x, player.position.y],
		"velocity": [player.velocity.x, player.velocity.y], "facing": player.get("facing"),
		"grounded": player.is_on_floor(), "frozen": player.get("controls_frozen"),
		"animation": animation.assigned_animation, "playing": animation.is_playing(),
		"phase": animation.current_animation_position,
		"visual_local_bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]}
	report.append(stage)
	print(JSON.stringify(stage))


func _visual_alpha_bounds(player: CharacterBody2D, rig: Node2D) -> Rect2:
	var result := Rect2()
	var initialized := false
	for node in rig.find_children("*", "Sprite2D", true, false):
		var sprite := node as Sprite2D
		var used := sprite.texture.get_image().get_used_rect()
		var points := [used.position, used.position + Vector2i(used.size.x, 0), used.end, used.position + Vector2i(0, used.size.y)]
		for point in points:
			var local := player.to_local(sprite.to_global(Vector2(point)))
			if initialized:
				result = result.expand(local)
			else:
				result = Rect2(local, Vector2.ZERO)
				initialized = true
	return result


func _settle(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame
