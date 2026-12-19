extends SceneTree
const SESSION := preload("res://maps/painted_session.tscn")
const SAVE := preload("res://maps/painted_save.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var session = SESSION.instantiate()
	session.save_path = "user://axe-integration-test.json"
	root.add_child(session)
	await _frames(8)
	session._start_new()
	await _frames(6)
	var map = session.map
	var data := {"progress": {"has_bow": false, "has_axe": false, "has_soul": false, "won": false}, "checkpoints": {"mountain": "spawn", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {}}
	data.progress.has_bow = true
	data.progress.has_axe = true
	map.apply_campaign(data)
	await _frames(3)
	_check(map.has_axe and map.player.can_axe, "loading an axe-owning campaign enables axe combat")
	_check(session._save_current(), "campaign saves the existing axe ownership flag")
	map.player.can_axe = false
	map.apply_campaign(SAVE.read_save(session.save_path).data)
	await _frames(3)
	_check(map.player.can_axe, "reloading the saved campaign restores axe combat")
	map.enter_sword_trial()
	_check(map.trial_active and not map.player.can_axe, "sword practice temporarily disables axe combat")
	map.sword_trial.exit()
	await _frames(3)
	_check(not map.trial_active and map.player.can_axe, "leaving practice restores acquired axe combat")
	session.queue_free()
	await _frames(3)
	print("AXE_CAMPAIGN failures=%d" % failures)
	quit(1 if failures else 0)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, message: String) -> void:
	if ok: print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
