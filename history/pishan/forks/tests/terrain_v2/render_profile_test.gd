extends SceneTree
## A stationary, warmed-up viewport sample, separate from the campaign proof.
## Reports measurements for this machine; it does not assert all-platform FPS.
const SCENE = preload("res://maps/painted_map.tscn")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Render profile requires a real GUI renderer")
		quit(1)
		return
	root.size = Vector2i(1280, 720)
	var map = SCENE.instantiate()
	root.add_child(map)
	var warmup_end := Time.get_ticks_msec() + 2000
	var warmup_frames := 0
	while Time.get_ticks_msec() < warmup_end:
		await process_frame
		warmup_frames += 1
	var cpu: Array[float] = []
	var physics: Array[float] = []
	var intervals: Array[float] = []
	var last := Time.get_ticks_usec()
	for sample in 300:
		await process_frame
		var now := Time.get_ticks_usec()
		intervals.append(float(now - last) / 1000.0)
		last = now
		cpu.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	cpu.sort()
	physics.sort()
	intervals.sort()
	var summary := {"renderer": DisplayServer.get_name(), "viewport": [1280, 720],
		"samples": cpu.size(), "warmup_frames": warmup_frames, "warmup_ms": 2000,
		"median_process_ms": cpu[150], "p95_process_ms": cpu[285],
		"p95_physics_ms": physics[285], "p95_frame_interval_ms": intervals[285],
		"median_frame_interval_ms": intervals[150],
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"terrain_active": map.terrain_v2_active,
		"note": "stationary spawn viewport; local sample, excludes initial loading"}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://generatedpreviews/terrain-v2-input"))
	var file := FileAccess.open("res://generatedpreviews/terrain-v2-input/render-profile.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(summary, "  "))
	file.close()
	print("RENDER_PROFILE " + JSON.stringify(summary))
	map.queue_free()
	await process_frame
	quit(0)
