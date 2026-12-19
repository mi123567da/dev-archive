extends "res://tests/painted_map_traversal_test.gd"
## Reuse the existing input navigator, ONLY its fresh-scene continuous campaign.
## No isolated route setup, position assignment, ability granting or save loading.
const OUTPUT := "res://generatedpreviews/terrain-v2-input/"
var trace_file: FileAccess
var tick := 0
var sampled_player := 0
var last_position := Vector2.ZERO
var last_transfers := 0
var discontinuities := 0
var captures := 0
var last_flags := ""
var seen_transfers := 0
var rendered := false
var peak_process_ms := 0.0

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	root.size = Vector2i(1280, 720)
	rendered = DisplayServer.get_name() != "headless"
	trace_file = FileAccess.open(OUTPUT + "input-trace.jsonl", FileAccess.WRITE)
	map = SCENE.instantiate()
	root.add_child(map)
	await _settle(12)
	player = map.player
	validated_hash = map.collision_source_sha256
	_check(map.terrain_v2_active, "continuous run uses active terrain v2")
	await _continuous_story()
	_release()
	await _settle(4)
	_check(map.won and map.has_bow and map.has_axe and map.has_soul, "fresh-input campaign has bow, axe, soul and rescue result")
	_check(map.recoveries == 0 and map.portal_transfers == 2, "campaign and all returns have zero recoveries and exactly two native portal transfers")
	_check(discontinuities == 0, "per-frame audit found no large position discontinuity except the two native portals")
	await _capture("rescue-complete")
	var summary := {"passed": failures == 0, "failures": failures, "physics_ticks": tick,
		"recoveries": map.recoveries, "portal_transfers": map.portal_transfers,
		"unexplained_discontinuities": discontinuities, "won": map.won,
		"has_bow": map.has_bow, "has_axe": map.has_axe, "has_soul": map.has_soul,
		"renderer": DisplayServer.get_name(), "gui_captures": captures,
		"source_sha256": validated_hash, "peak_process_ms": peak_process_ms,
		"setup": "fresh scene; no coordinate assignments or granted progression"}
	var file := FileAccess.open(OUTPUT + "summary.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(summary, "  "))
	file.close()
	trace_file.close()
	print("CONTINUOUS_INPUT " + JSON.stringify(summary))
	map.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _settle(frames: int) -> void:
	for frame in frames:
		await physics_frame
		await process_frame
		tick += 1
		if not is_instance_valid(player) or not is_instance_valid(map):
			continue
		var instance := player.get_instance_id()
		if sampled_player == instance:
			var distance := player.global_position.distance_to(last_position)
			if distance > 90.0 and map.portal_transfers == last_transfers:
				discontinuities += 1
				printerr("Unexpected movement at tick %d distance %.1f" % [tick, distance])
		sampled_player = instance
		last_position = player.global_position
		last_transfers = map.portal_transfers
		var pressed: Array[String] = []
		for action in ["move_left", "move_right", "move_down", "move_up", "jump", "interact"]:
			if Input.is_action_pressed(action):
				pressed.append(action)
		trace_file.store_line(JSON.stringify({"tick": tick, "input": pressed,
			"position": [player.global_position.x, player.global_position.y],
			"floor": player.is_on_floor(), "recoveries": map.recoveries,
			"portal_transfers": map.portal_transfers, "region": map.active_region,
			"progress": [map.has_bow, map.has_axe, map.has_soul, map.won]}))
		if tick % 120 == 0:
			trace_file.flush()
		peak_process_ms = maxf(peak_process_ms, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)

func _follow(waypoints: Array, tag: String, reset_count: int) -> bool:
	var ok := await super._follow(waypoints, tag, reset_count)
	print("INPUT_STAGE %s ok=%s tick=%d recoveries=%d" % [tag, ok, tick, map.recoveries])
	if ok:
		await _capture(tag)
	return ok

func _interact_now() -> void:
	await super._interact_now()
	var flags := "%s_%s_%s_%s" % [map.has_bow, map.has_axe, map.has_soul, map.won]
	if flags != last_flags or seen_transfers != map.portal_transfers:
		last_flags = flags
		seen_transfers = map.portal_transfers
		await _capture("interact_%s_portals%d" % [flags, seen_transfers])

func _capture(label: String) -> void:
	if not rendered:
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var error := frame.save_png(ProjectSettings.globalize_path(OUTPUT + label + ".png"))
	_check(error == OK, "GUI input-run capture " + label)
	captures += 1
