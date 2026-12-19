extends SceneTree
# Formal-journey capture: new game -> portal up-press -> underworld -> soul -> return portal -> mountain.
var dest: String
var log_rows := []

func _initialize() -> void:
	run.call_deferred()

func wf(n: int) -> void:
	for i in n:
		await process_frame

func shot(label: String, map: Node2D) -> void:
	await RenderingServer.frame_post_draw
	var cam = root.get_camera_2d()
	var row := {"label": label, "region": map.active_region, "player": str(map.player.global_position), "center": str(cam.get_screen_center_position()), "floor": map.player.is_on_floor(), "district": map.hd_art.current_district}
	print(row)
	log_rows.append(row)
	root.get_texture().get_image().save_png(dest.path_join(label + ".png"))

func run() -> void:
	seed(808)
	root.size = Vector2i(1280, 720)
	dest = OS.get_cmdline_user_args()[0]
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://ym08_capture.json"))
	var session = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	session.save_path = "user://ym08_capture.json"
	root.add_child(session)
	await wf(10)
	session._start_new()
	await wf(10)
	var map = session.map
	var player = map.player
	player.global_position = map.landmarks["upper_portal"] - Vector2(0, 2)
	player.velocity = Vector2.ZERO
	await wf(30)
	await shot("a_mountain_portal", map)
	while map.portal_cooldown > 0.0:
		await process_frame
	await wf(2)
	Input.action_press(&"move_up")
	await wf(8)
	Input.action_release(&"move_up")
	await wf(90)
	await shot("b_underworld_arrival", map)
	player.global_position = map.landmarks["soul"] - Vector2(0, 2)
	player.velocity = Vector2.ZERO
	map.camera.reset_smoothing()
	await wf(90)
	await shot("c_underworld_soul", map)
	player.global_position = map.landmarks["underworld_portal"] - Vector2(0, 2)
	player.velocity = Vector2.ZERO
	map.camera.reset_smoothing()
	await wf(60)
	while map.portal_cooldown > 0.0:
		await process_frame
	await wf(2)
	Input.action_press(&"move_up")
	await wf(8)
	Input.action_release(&"move_up")
	await wf(90)
	await shot("d_return_mountain", map)
	FileAccess.open(dest.path_join("rows.json"), FileAccess.WRITE).store_string(JSON.stringify(log_rows, "\t"))
	session.queue_free()
	await wf(2)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://ym08_capture.json"))
	quit()
