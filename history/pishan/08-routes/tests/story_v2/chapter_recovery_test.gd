extends SceneTree
const SCENE := preload("res://story/chapter_v2/forge_rescue.tscn")
const STATE := preload("res://story/chapter_v2/chapter_state.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var model := STATE.new()
	var snapshots: Array = [model.snapshot()]
	for event in [["break_seal", ""], ["free_workers", ""], ["follow_aliang", ""], ["inspect_wedge", ""], ["take_beam", ""], ["install_beam", "left"], ["take_beam", ""], ["install_beam", "right"], ["take_wedge", ""], ["start_forge", ""], ["hammer", "hot"], ["hammer", "hot"], ["hammer", "hot"], ["test_axe", ""]]:
		model.act(event[0], event[1])
		snapshots.append(model.snapshot())
	for snapshot in snapshots:
		var chapter := SCENE.instantiate()
		chapter.embedded_mode = true
		chapter.initial_snapshot = snapshot
		root.add_child(chapter)
		await _frames(6)
		_check(chapter.state.snapshot() == snapshot, "restore complete snapshot at " + snapshot.stage)
		_check(chapter.player.is_on_floor(), "resume on real floor at " + snapshot.stage)
		_check(chapter.gate.get_child(0).disabled == (snapshot.stage != "sealed"), "restore gate collision at " + snapshot.stage)
		chapter._toggle_pause()
		var point: Vector2 = chapter.player.position
		Input.action_press("move_right")
		await _frames(6)
		Input.action_release("move_right")
		_check(chapter.player.position == point, "pause prevents movement at " + snapshot.stage)
		chapter.queue_free()
		await _frames(2)
	print("CHAPTER_RECOVERY_COUNTS checks=%d failures=%d snapshots=%d" % [checks, failures, snapshots.size()])
	quit(1 if failures else 0)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _check(value: bool, label: String) -> void:
	checks += 1
	if value:
		print("PASS: " + label)
	else:
		failures += 1
		printerr("FAIL: " + label)
