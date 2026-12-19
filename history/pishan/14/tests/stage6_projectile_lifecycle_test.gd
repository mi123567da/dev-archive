extends SceneTree

const SESSION := preload("res://maps/painted_session.tscn")
var session: Node2D
var map: Node2D
var player: CharacterBody2D
var room: Node2D
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	print("USER_DATA_DIR=", OS.get_user_data_dir())
	session = SESSION.instantiate()
	session.save_path = "user://stage6_projectile_lifecycle.json"
	root.add_child(session)
	await _ticks(8)
	session._start_new()
	map = session.map
	player = map.player
	room = map.trial
	# Explicit bow-ownership fixture; every tested arrow uses real mapped J input.
	map.apply_campaign({"progress":{"has_bow":true},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{}})
	await _ticks(8)
	map.enter_trial()
	await _ticks(5)
	_check(room.active and room.guardian.health == 5, "fresh bow trial starts at full guardian health")
	await _tap(KEY_J)
	_check(_arrows().size() == 1 and room.guardian.health == 5, "one real J press launches one arrow still travelling toward the guardian")
	var outgoing: Array = _arrows()
	await _tap(KEY_E)
	_check(not room.active and not map.trial_active, "real E cancels the encounter at the entrance")
	await _ticks(110)
	print("AFTER_CANCEL arrows=", _arrows().size(), " guardian_hp=", room.guardian.health)
	_check(_arrows().is_empty(), "cancelled encounter has no frozen player arrows after their normal lifetime")
	map.enter_trial()
	await _ticks(5)
	var shots_before: int = player.shots_fired
	await _ticks(50)
	print("AFTER_RETRY arrows=", _arrows().size(), " guardian_hp=", room.guardian.health, " new_shots=", player.shots_fired-shots_before)
	_check(player.shots_fired == shots_before, "retry observation sends no new attack input")
	_check(room.guardian.health == 5, "retry guardian cannot be damaged by an arrow from the cancelled round")
	_check(outgoing.all(func(arrow): return not is_instance_valid(arrow)), "cancel removes every owned player arrow")
	room.exit()
	await _ticks(4)
	session.queue_free()
	await _ticks(3)
	print("STAGE6_PROJECTILE_LIFECYCLE checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

func _arrows() -> Array:
	return room.get_children().filter(func(child): return child.is_in_group("bullet"))

func _tap(code: Key) -> void:
	_key(code, true)
	await _ticks(2)
	_key(code, false)
	await _ticks(2)

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, description: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", description)
	else:
		failures += 1
		printerr("FAIL: ", description)
