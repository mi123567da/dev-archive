extends SceneTree
const SCENE = preload("res://maps/painted_map.tscn")
var view: SubViewport
var failures := 0
var records: Array[Dictionary] = []
var output := ""

func _initialize() -> void:
	root.unfocusable = true
	root.hide()
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("GPU capture requires an actual renderer")
		quit(1)
		return
	var label := OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "natural"
	output = ProjectSettings.globalize_path("res://../visual/" + label)
	DirAccess.make_dir_recursive_absolute(output)
	view = SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var map = SCENE.instantiate()
	view.add_child(map)
	await _settle(25)
	for key in ["spawn", "forge", "mother_mid", "bow", "summit", "underworld_portal"]:
		map.active_region = "underworld" if key == "underworld_portal" else "mountain"
		map.player.global_position = map.landmark_position(key) - Vector2(0, 2)
		map.player.velocity = Vector2.ZERO
		map.player.reset_air_jumps()
		map.camera.reset_smoothing()
		await _settle(24)
		var body: StaticBody2D = map.standing_body()
		var expected := String(map.map_data.landmarks[key].surface_id)
		var grounded: bool = map.player.is_on_floor() and body != null and String(body.get_meta("platform_id", "")) == expected
		if not grounded:
			failures += 1
		await process_frame
		RenderingServer.force_draw(false)
		var snapshot := view.get_texture().get_image()
		var saved := snapshot.save_png(output.path_join(key + ".png"))
		if saved != OK:
			failures += 1
		var record := {"landmark":key, "grounded":grounded, "expected_surface":expected, "actual_surface":String(body.name) if body != null else "none", "position":str(map.player.global_position), "file":output.path_join(key + ".png"), "save_error":saved, "renderer":DisplayServer.get_name()}
		records.append(record)
		print("GPU_CAPTURE " + JSON.stringify(record))
	# A fixed inspection camera records real rendered fissure geometry. These
	# two views are separate from the six grounded gameplay captures above.
	map.camera.enabled = false
	map.active_region = "mountain"
	map.player.global_position = map.landmark_position("spawn") - Vector2(0, 2)
	map.set_session_paused(true)
	map.set_process(false)
	map.get_node("PaintedMapHUD").hide()
	var inspection := Camera2D.new()
	inspection.position = Vector2(782, 505) * map.map_scale
	inspection.zoom = Vector2.ONE * 1.10
	view.add_child(inspection)
	for opened in [false, true]:
		map.central_split.set_open(opened)
		map._refresh_split_geometry()
		await _settle(3)
		map.hd_art.set_region("mountain")
		map.hd_art.update_camera(inspection.position, Vector2(1280, 720) / 1.10)
		RenderingServer.force_draw(false)
		var name := "central-split-open" if opened else "central-split-closed"
		var saved := view.get_texture().get_image().save_png(output.path_join(name + ".png"))
		if saved != OK:
			failures += 1
		records.append({"inspection":name, "opened":opened, "save_error":saved, "file":output.path_join(name + ".png"), "renderer":DisplayServer.get_name()})
	var file := FileAccess.open(output.path_join("capture-report.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"records":records,"failures":failures,"collision_sha256":map.collision_source_sha256,"viewport":[1280,720]}, "  "))
	file.close()
	map.queue_free()
	await process_frame
	print("NATURAL_CAPTURE failures=%d" % failures)
	quit(0 if failures == 0 else 1)

func _settle(frames: int) -> void:
	for frame in frames:
		await physics_frame
		await process_frame