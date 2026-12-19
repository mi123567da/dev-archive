extends SceneTree

var view: SubViewport
var session: Node2D
var map: Node2D
var player: CharacterBody2D
var failures := 0
var graphical := false
var output := ""
var rows: Array = []

func _initialize() -> void:
	root.unfocusable = true
	if DisplayServer.get_name() != "headless": root.hide()
	call_deferred("run")

func run() -> void:
	var expected := OS.get_environment("PISHAN_STAGE6_TEST_APPDATA").replace("\\", "/")
	if expected.is_empty() or not OS.get_user_data_dir().replace("\\", "/").begins_with(expected + "/"):
		printerr("FAIL: isolated user directory required")
		quit(2)
		return
	graphical = DisplayServer.get_name() != "headless"
	output = OS.get_user_data_dir().path_join("camera-captures")
	DirAccess.make_dir_recursive_absolute(output)
	view = SubViewport.new()
	view.size = Vector2i(1280,720)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.gui_embed_subwindows = true
	root.add_child(view)
	session = preload("res://maps/painted_session.tscn").instantiate()
	session.save_path = "user://camera-journey.json"
	view.add_child(session)
	await ticks(8)
	session._start_new()
	map = session.map
	player = map.player
	await ticks(15)
	check(exploration_camera(), "new journey fits the visible width and uses exploration offset -110")
	check(player.is_on_floor() and body_visible(), "spawn collision and full character remain inside viewport")
	await capture("01-spawn")
	var start := player.global_position
	Input.action_press("move_right")
	var all_visible := true
	for index in 30:
		await ticks(1)
		all_visible = all_visible and body_visible()
	Input.action_release("move_right")
	check(player.global_position.x > start.x + 150 and all_visible, "actual rightward movement remains visible while camera follows")
	Input.action_press("jump")
	await ticks(1)
	Input.action_release("jump")
	var jumps_visible := true
	for index in 18:
		await ticks(1)
		jumps_visible = jumps_visible and body_visible()
	await capture("02-jump")
	Input.action_press("jump")
	await ticks(1)
	Input.action_release("jump")
	check(player.jumps_used == 2 and player.velocity.y < -500, "actual second jump remains responsive with close camera")
	for index in 90:
		await ticks(1)
		jumps_visible = jumps_visible and body_visible()
		if player.is_on_floor(): break
	check(jumps_visible and player.is_on_floor(), "double jump and landing keep full body within view")
	# Enter via real input at the existing optional encounter, never move the marker.
	for index in 100:
		var distance: float = map.sword_entry.x - player.global_position.x
		if absf(distance) < 8: break
		Input.action_press("move_right" if distance > 0 else "move_left")
		await ticks(1)
		Input.action_release("move_right")
		Input.action_release("move_left")
	await ticks(4)
	Input.action_press("interact")
	await ticks(1)
	Input.action_release("interact")
	await ticks(8)
	check(map.sword_trial.active, "real interaction enters optional sword encounter")
	check(combat_camera(), "sword room retains original 1.30 zoom and -140 offset")
	await capture("03-sword-room")
	map.sword_trial.exit()
	await ticks(10)
	check(exploration_camera() and body_visible(), "sword exit restores close exploration view and visible player")
	map.has_bow = true
	player.can_shoot = true
	map.enter_trial()
	await ticks(6)
	check(combat_camera(), "bow trial retains original combat framing")
	map.trial._start_trial_round()
	await ticks(4)
	check(combat_camera(), "trial retry does not overwrite saved exploration camera")
	map.trial.exit()
	await ticks(8)
	check(exploration_camera(), "bow trial exit restores exact exploration offset")
	map.set_map_open(true)
	await ticks(4)
	check(map.map_open and player.controls_frozen and map.overview_route.points.size() > 1, "independent overview route remains available and pauses play")
	await capture("04-overview")
	map.set_map_open(false)
	map.controls._open_menu()
	await ticks(4)
	check(player.controls_frozen and map.controls.settings_open, "settings still pauses close-camera exploration")
	await capture("05-settings")
	map.controls._close_menu()
	await ticks(4)
	session._save_and_title()
	await ticks(4)
	session._continue_game()
	await ticks(12)
	check(exploration_camera() and session.journey_initialized and not player.controls_frozen, "isolated save and continue restore playable close camera")
	# Explicit static location fixtures, independent of full route traversal suite.
	for fixture in [["bow","mountain"],["soul","underworld"],["summit","mountain"]]:
		map.active_region = fixture[1]
		player.global_position = map.landmark_position(fixture[0]) - Vector2(0,2)
		player.reset_air_jumps()
		map.camera.reset_smoothing()
		await ticks(12)
		check(body_visible(), "location fixture keeps body visible: " + fixture[0])
		await capture("06-location-" + fixture[0])
	session._confirm_new()
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await ticks(10)
	check(exploration_camera() and not map.has_bow and map.active_region == "mountain", "new journey resets progress and retains exploration view")
	var file := FileAccess.open(output.path_join("measurements.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(rows,"  "))
	file.close()
	session.queue_free()
	await ticks(2)
	quit(1 if failures else 0)

func exploration_camera() -> bool:
	var width: float = map.get_viewport_rect().size.x / map.camera.zoom.x
	return absf(width - 970.0) < 1.0 and is_equal_approx(map.camera.zoom.x, map.camera.zoom.y) and is_equal_approx(map.camera.position.y, -110)

func combat_camera() -> bool:
	return map.camera.zoom.is_equal_approx(Vector2(1.3,1.3)) and map.camera.position.is_equal_approx(Vector2(0,-140))

func body_visible() -> bool:
	var foot := player.get_global_transform_with_canvas().origin
	var screen := Rect2(Vector2.ZERO, view.get_visible_rect().size)
	return screen.has_point(foot) and screen.has_point(foot - Vector2(0,80) * map.camera.zoom)

func capture(label: String) -> void:
	rows.append({"label":label,"zoom":str(map.camera.zoom),"offset":str(map.camera.position),"player_world":str(player.global_position),"player_view":str(player.get_global_transform_with_canvas().origin),"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"process_seconds":Performance.get_monitor(Performance.TIME_PROCESS),"static_memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC)})
	if graphical:
		await RenderingServer.frame_post_draw
		check(view.get_texture().get_image().save_png(output.path_join(label + ".png")) == OK, "captured " + label)

func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func check(condition: bool, message: String) -> void:
	if condition: print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
