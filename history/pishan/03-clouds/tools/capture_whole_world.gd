extends SceneTree
## Capture the unchanged playable world with Godot's real GUI renderer.
const MAIN_SCENE := preload("res://main.tscn")
const WORLD_BOUNDS := Rect2(0.0, -3400.0, 12000.0, 6800.0)
const OUTPUT_SIZE := Vector2i(6200, 3540)
const OUTPUT_DIR := "res://generatedpreviews/whole-world"
const OUTPUT_FILE := OUTPUT_DIR + "/劈山_完整地图实景.png"

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var viewport := SubViewport.new()
	viewport.name = "WholeWorldCapture"
	viewport.size = OUTPUT_SIZE
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.world_2d = World2D.new()
	root.add_child(viewport)
	var scene := MAIN_SCENE.instantiate() as Node2D
	viewport.add_child(scene)
	var player := scene.get("player") as CharacterBody2D
	var camera := player.get_node_or_null("Camera2D") as Camera2D
	if player == null or camera == null:
		printerr("FAIL: real game camera unavailable")
		quit(1)
		return
	for frame in 30:
		await physics_frame
		await process_frame
	scene.set_process(false)
	scene.set_physics_process(false)
	player.set("controls_frozen", true)
	player.set_physics_process(false)
	_hide_ui(scene)
	var controls := scene.get("controls") as Node
	controls.set_process(false)
	controls.set_process_input(false)
	controls.set_process_unhandled_input(false)
	camera.position_smoothing_enabled = false
	camera.rotation_smoothing_enabled = false
	camera.drag_horizontal_enabled = false
	camera.drag_vertical_enabled = false
	camera.limit_left = -1000000
	camera.limit_top = -1000000
	camera.limit_right = 1000000
	camera.limit_bottom = 1000000
	camera.offset = Vector2.ZERO
	camera.zoom = Vector2(0.5, 0.5)
	camera.global_position = WORLD_BOUNDS.get_center()
	camera.make_current()
	camera.reset_smoothing()
	camera.force_update_scroll()
	for frame in 8:
		await process_frame
		await RenderingServer.frame_post_draw
	var transform := viewport.get_canvas_transform()
	var visible_min := transform.affine_inverse() * Vector2.ZERO
	var visible_max := transform.affine_inverse() * Vector2(OUTPUT_SIZE)
	var visible_world := Rect2(visible_min, visible_max - visible_min)
	if not visible_world.encloses(WORLD_BOUNDS):
		printerr("FAIL: world clipped: ", visible_world)
		quit(1)
		return
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != OUTPUT_SIZE:
		printerr("FAIL: actual renderer image invalid")
		quit(1)
		return
	var save_error := image.save_png(ProjectSettings.globalize_path(OUTPUT_FILE))
	if save_error != OK:
		printerr("FAIL: PNG save error ", save_error)
		quit(1)
		return
	var report := FileAccess.open(OUTPUT_DIR + "/.capture-verification.txt", FileAccess.WRITE)
	if report != null:
		report.store_line("Actual main.tscn rendered by Godot GUI/OpenGL into SubViewport.")
		report.store_line("size=%s world_bounds=%s visible_world=%s camera=%s zoom=%s" % [OUTPUT_SIZE, WORLD_BOUNDS, visible_world, camera.get_screen_center_position(), camera.zoom])
		report.store_line("default gates retained; HUD CanvasLayers hidden; full world bounds enclosed")
	print("PASS: WHOLE_WORLD ", ProjectSettings.globalize_path(OUTPUT_FILE), " size=", image.get_size(), " visible=", visible_world)
	quit(0)

func _hide_ui(node: Node) -> void:
	if node is CanvasLayer:
		node.hide()
	for child in node.get_children():
		_hide_ui(child)
