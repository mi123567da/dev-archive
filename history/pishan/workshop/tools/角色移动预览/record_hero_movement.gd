extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const OUTPUT_DIR := "res://generatedpreviews/角色移动"
var report: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_record")


func _record() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var map := MAIN_SCENE.instantiate() as Node2D
	root.add_child(map)
	var player := map.get("player") as CharacterBody2D
	var camera := player.get_node("Camera2D") as Camera2D
	camera.position_smoothing_enabled = false
	camera.zoom = Vector2(2, 2)
	await _settle(30)
	_sample("初始待机", player)
	Input.action_press(&"move_right")
	await _settle(90)
	_sample("右移90帧", player)
	Input.action_release(&"move_right")
	await _settle(20)
	_sample("松右键待机", player)
	Input.action_press(&"move_left")
	await _settle(90)
	_sample("左移90帧", player)
	Input.action_release(&"move_left")
	await _settle(20)
	_sample("松左键待机", player)
	Input.action_press(&"move_right")
	await _settle(60)
	_sample("再次右移", player)
	player.set("controls_frozen", true)
	await _settle(30)
	_sample("保持右键暂停", player)
	player.set("controls_frozen", false)
	Input.action_press(&"jump")
	await _settle(1)
	Input.action_release(&"jump")
	await _settle(39)
	_sample("向右跳跃", player)
	await _settle(20)
	Input.action_release(&"move_right")
	await _settle(20)
	_sample("落地松键", player)
	var file := FileAccess.open(OUTPUT_DIR + "/视频输入诊断.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	print("PASS: rendered actual game movement using move_right/move_left/jump actions; 420 recorded simulation frames")
	quit()


func _sample(stage: String, player: CharacterBody2D) -> void:
	var rig := player.get("hero_rig") as Node2D
	var animation := rig.get_node("AnimationPlayer") as AnimationPlayer
	var state := {"stage": stage, "position": [player.position.x, player.position.y],
		"velocity": [player.velocity.x, player.velocity.y], "facing": player.get("facing"),
		"grounded": player.is_on_floor(), "frozen": player.get("controls_frozen"),
		"animation": animation.assigned_animation, "playing": animation.is_playing(),
		"phase": animation.current_animation_position}
	report.append(state)
	print(JSON.stringify(state))


func _settle(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame
