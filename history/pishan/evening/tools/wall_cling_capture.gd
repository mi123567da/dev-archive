extends SceneTree

const PLAYER_SCRIPT := preload("res://player.gd")
const OUTPUT_DIR := "res://generatedpreviews/wall-cling"
var player: CharacterBody2D
var status: Label
var kicks := 0
var frame_number := 0
var heights: Array[float] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("GUI renderer required for wall-cling video")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR + "/frames"))
	DisplayServer.window_set_size(Vector2i(960, 540))
	root.content_scale_size = Vector2i(960, 540)
	RenderingServer.set_default_clear_color(Color("182c33"))
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var stage := Node2D.new()
	root.add_child(stage)
	for y in range(150, 501, 50):
		var line := Line2D.new()
		line.points = PackedVector2Array([Vector2(180, y), Vector2(630, y)])
		line.default_color = Color("36545d")
		line.width = 1.0
		stage.add_child(line)
		var mark := Label.new()
		mark.position = Vector2(125, y - 12)
		mark.text = str(500 - y) + " px"
		stage.add_child(mark)
	_box(stage, Vector2(655, 180), Vector2(50, 640), true, Color("9caa86"))
	_box(stage, Vector2(480, 520), Vector2(960, 40), false, Color("63776a"))
	status = Label.new()
	status.position = Vector2(28, 24)
	status.add_theme_font_size_override("font_size", 22)
	stage.add_child(status)
	player = CharacterBody2D.new()
	player.set_script(PLAYER_SCRIPT)
	stage.add_child(player)
	player.position = Vector2(600, 460)
	player.reset_air_jumps()
	player.set("jumps_used", 2)
	_action(&"move_right", true)
	var contact_frames := 0
	for frame in 150:
		_action(&"jump", false)
		if float(player.get("_wall_cling_time")) > 0.0 and kicks < 3:
			contact_frames += 1
			if contact_frames == 4:
				heights.append(player.position.y)
				_action(&"jump", true)
				kicks += 1
				contact_frames = 0
		else:
			contact_frames = 0
		status.text = "Real Godot physics | Same wall climb: %d / 3\nCling %.2fs | Slide limit 140 | Fresh jump only" % [kicks, float(player.get("_wall_cling_time"))]
		await physics_frame
		await process_frame
		await RenderingServer.frame_post_draw
		if frame % 2 == 0:
			var image := root.get_texture().get_image()
			var path := "%s/frames/%04d.png" % [OUTPUT_DIR, frame_number]
			if image.save_png(ProjectSettings.globalize_path(path)) != OK:
				quit(1)
				return
			frame_number += 1
	_action(&"move_right", false)
	_action(&"jump", false)
	var evidence := FileAccess.open(OUTPUT_DIR + "/gui-evidence.txt", FileAccess.WRITE)
	evidence.store_string("renderer=%s\nkicks=%d\npre_kick_feet_y=%s\nframes=%d\n" % [DisplayServer.get_name(), kicks, heights, frame_number])
	print("GUI_WALL_CAPTURE kicks=%d heights=%s frames=%d" % [kicks, heights, frame_number])
	quit(0 if kicks == 3 and heights[2] < heights[0] - 150.0 else 1)

func _box(stage: Node2D, center: Vector2, size: Vector2, climbable: bool, color: Color) -> void:
	var body := StaticBody2D.new()
	body.position = center
	body.set_meta("wall_climbable", climbable)
	var shape := RectangleShape2D.new()
	shape.size = size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.add_child(collision)
	var visual := Polygon2D.new()
	visual.polygon = PackedVector2Array([size * Vector2(-0.5, -0.5), size * Vector2(0.5, -0.5), size * Vector2(0.5, 0.5), size * Vector2(-0.5, 0.5)])
	visual.color = color
	body.add_child(visual)
	stage.add_child(body)

func _action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
