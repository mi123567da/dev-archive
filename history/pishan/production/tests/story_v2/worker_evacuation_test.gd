extends "res://tests/story_v2/chapter_playthrough_test.gd"
## Run in an isolated project copy, like the full chapter playthrough.
const SAVE := "res://story/chapter_v2/.local/evacuation_test.json"

func _run() -> void:
	chapter = SCENE.instantiate()
	chapter.save_path = SAVE
	root.add_child(chapter)
	chapter._new_game()
	await _frames(6)
	await _walk(430)
	Input.action_press("shoot")
	await _frames(24)
	Input.action_release("shoot")
	_check(chapter.state.stage == "opened", "arrow opened detention gate")
	var before := FileAccess.get_file_as_bytes(SAVE)
	await _walk(815)
	await _interact()
	await _frames(20)
	_check(chapter.state.stage == "rescued", "interact commits rescue")
	for i in 3:
		var motion = chapter.evacuation
		var x: float = motion.foot_position(i, true).x
		var a: float = motion.CAPTIVE[i].x
		var b: float = motion.SAFE[i].x
		_check(x > minf(a, b) and x < maxf(a, b), "worker %d is walking between endpoints" % i)
	await _capture("evacuating")
	await _reopen()
	_check(chapter.state.stage == "rescued", "re-entry during evacuation keeps rescue")
	for i in 3:
		_check(chapter.evacuation.foot_position(i, true).is_equal_approx(chapter.evacuation.SAFE[i]), "worker %d resumes at safety" % i)
	var file := FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_buffer(before)
	file.close()
	await _reopen()
	_check(chapter.state.stage == "opened", "earlier disk save restores captives")
	await _walk(815)
	await _interact()
	await _frames(80)
	for i in 3:
		_check(chapter.evacuation.foot_position(i, true).is_equal_approx(chapter.evacuation.SAFE[i]), "worker %d arrives after replay" % i)
	await _walk(1230)
	await _interact()
	_check(chapter.state.stage == "guided", "rescued Aliang gives the next objective")
	print("EVACUATION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _reopen() -> void:
	chapter.queue_free()
	await _frames(3)
	chapter = SCENE.instantiate()
	chapter.save_path = SAVE
	root.add_child(chapter)
	chapter._start(true)
	await _frames(8)
