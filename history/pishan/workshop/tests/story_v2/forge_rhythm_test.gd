extends SceneTree

const SCENE := preload("res://story/chapter_v2/forge_rescue.tscn")
var chapter
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	chapter = SCENE.instantiate()
	chapter.embedded_mode = true
	chapter.initial_snapshot = {"version": 1, "chapter_id": "west_forge_v35", "stage": "forging", "supports": ["left", "right"], "carrying": false, "hammer_hits": 1}
	root.add_child(chapter)
	for frame in 8:
		await physics_frame
	check(chapter.meter.visible and chapter.player.is_on_floor() and chapter.state.hammer_hits == 1, "v1 partial forge resumes in reach")
	for sample in [[0.12, "过早", 1], [0.77, "过晚", 1], [0.30, "过早", 1], [0.40, "正中", 2], [0.36, "正中", 3]]:
		var budget := 240
		while budget > 0 and absf(chapter.meter.phase - sample[0]) > 0.005:
			budget -= 1
			await physics_frame
		check(budget > 0, "reached input phase")
		Input.action_press("interact")
		await physics_frame
		await physics_frame
		Input.action_release("interact")
		await physics_frame
		check(chapter.message_label.text.begins_with(sample[1]) and chapter.state.hammer_hits == sample[2], "phase %.4f hits %d  %s" % [chapter.meter.last_strike, chapter.state.hammer_hits, chapter.message_label.text])
		if DisplayServer.get_name() != "headless" and not OS.get_environment("FORGE_CAPTURE").is_empty():
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(OS.get_environment("FORGE_CAPTURE").path_join("%02d.png" % int(sample[0] * 100))) == OK, "render captured")
	check(chapter.state.stage == "axe_forged" and not chapter.meter.visible, "third blow completes forge")
	for edge in [[0.34999, false], [0.35, true], [0.65, true], [0.65001, false]]:
		check(chapter.meter.record_strike(edge[0]) == edge[1], "window %.5f" % edge[0])
	quit(1 if failures else 0)

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1
