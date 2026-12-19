extends SceneTree
const SCENE := preload("res://maps/painted_map.tscn")
const OUTPUT := "res://generatedpreviews/painted-map/"
var report: PackedStringArray = []
var failures := 0
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Capture refused: a real GUI renderer is required")
		quit(1)
		return
	root.size = Vector2i(1280,720)
	var map := SCENE.instantiate()
	root.add_child(map)
	await _settle(25)
	report.append("display_server="+DisplayServer.get_name())
	report.append("viewport="+str(root.size))
	report.append("collision_json_sha256="+map.collision_source_sha256)
	report.append("original_image_sha256="+_file_sha(String(map.map_data.image.path)))
	report.append("default_main_scene="+String(ProjectSettings.get_setting("application/run/main_scene")))
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args[0] != map.collision_source_sha256:
		printerr("Capture refused: expected JSON SHA %s but loaded %s" % [args[0],map.collision_source_sha256])
		quit(1)
		return
	if map.player == null:
		printerr("Missing painted map player")
		quit(1)
		return
	for key in ["spawn","bow","forge","summit","upper_portal","underworld_portal","soul"]:
		map.active_region = "underworld" if key in ["underworld_portal","soul"] else "mountain"
		map.player.global_position = map.landmark_position(key)-Vector2(0,2)
		map.player.reset_air_jumps()
		map.camera.position.x = 0
		map.camera.reset_smoothing()
		await _settle(20)
		var floor_body: StaticBody2D = map.standing_body()
		var expected_surface := String(map.map_data.landmarks[key].surface_id)
		if not map.player.is_on_floor() or floor_body == null or String(floor_body.get_meta("platform_id","")) != expected_surface:
			failures += 1
			printerr("Capture refused: %s player is not grounded on %s at %s" % [key,expected_surface,map.player.global_position])
			continue
		report.append("%s floor=true position=%s surface=%s" % [key,map.player.global_position,floor_body.name])
		await _capture(key+".png")
	# Capture normal story states as well as the unchanged geometry overview.
	map.active_region = "mountain"
	map.player.global_position = map.landmark_position("spawn")-Vector2(0,2)
	map.player.reset_air_jumps()
	map.camera.reset_smoothing()
	await _settle(20)
	map.set_map_open(true)
	await _settle(2)
	await _capture("full_map.png")
	map.set_debug_collision(true)
	await _settle(2)
	await _capture("collision_overlay.png")
	map.set_map_open(false)
	map.set_debug_collision(false)
	map.has_bow = true
	map.player.global_position = map.landmark_position("bow")-Vector2(0,2)
	map.player.reset_air_jumps()
	await _settle(20)
	map.set_map_open(true)
	await _settle(2)
	await _capture("bow_return_route.png")
	map.set_map_open(false)
	map.has_axe = true
	map.has_soul = true
	map.active_region = "underworld"
	map.player.global_position = map.landmark_position("soul")-Vector2(0,2)
	map.player.reset_air_jumps()
	map.camera.reset_smoothing()
	await _settle(20)
	map.set_map_open(true)
	await _settle(2)
	await _capture("soul_return_route.png")
	map.set_map_open(false)
	map.active_region = "mountain"
	map.player.global_position = map.landmark_position("upper_portal")-Vector2(0,2)
	map.player.reset_air_jumps()
	map.camera.reset_smoothing()
	await _settle(20)
	map.set_map_open(true)
	await _settle(2)
	await _capture("summit_route.png")
	map.set_map_open(false)
	map.controls._open_menu()
	await _settle(2)
	await _capture("controls_settings.png")
	map.controls._close_menu()
	if _file_sha("res://data/painted_collision.json") != map.collision_source_sha256:
		failures += 1
		printerr("Capture refused: collision source changed while capturing")
	var output := FileAccess.open(OUTPUT+"capture-report.txt",FileAccess.WRITE)
	output.store_string("GUI viewport captures; normal-camera frames require a grounded character on its actual landmark surface.\n"+"\n".join(report)+"\nfailures=%d" % failures)
	print("Painted GUI captures failures: %d" % failures)
	quit(0 if failures == 0 else 1)
func _file_sha(path: String) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(FileAccess.get_file_as_bytes(path))
	return hashing.finish().hex_encode()
func _capture(name_value: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		failures += 1
		return
	var error := image.save_png(ProjectSettings.globalize_path(OUTPUT+name_value))
	if error != OK:
		failures += 1
	print("CAPTURE "+name_value)
func _settle(frames: int) -> void:
	for frame in frames:
		await physics_frame
		await process_frame
