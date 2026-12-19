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
	session.save_path = "user://stage6_projectile_boundaries.json"
	root.add_child(session)
	await _ticks(8)
	session._start_new()
	map = session.map
	player = map.player
	room = map.trial
	map.apply_campaign({"progress":{"has_bow":true},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{}})
	await _ticks(8)
	map.enter_trial()
	await _ticks(5)
	await _tap(KEY_J)
	var arrow: Node2D = _arrows()[0]
	var arrow_position: Vector2 = arrow.position
	var lifetime: float = arrow.remaining
	room.set_paused(true)
	await _ticks(20)
	_check(is_instance_valid(arrow) and arrow.position == arrow_position and arrow.remaining == lifetime, "pause retains the current arrow and freezes its travel and lifetime")
	room.set_paused(false)
	await _ticks(45)
	_check(room.guardian.health == 4, "resuming the same round lets the original arrow hit normally")
	# Win through real held J, then leave a real in-flight shot while walking to retry.
	_key(KEY_J, true)
	await _ticks(100)
	_key(KEY_J, false)
	_check(room.trial_won, "held bow input still completes the live round")
	await _ticks(110)
	_check(_arrows().is_empty(), "arrows expire normally after victory")
	for i in 90:
		if player.position.x >= 650.0: break
		_key(KEY_D, true)
		await _ticks(1)
	_key(KEY_D, false)
	await _ticks(3)
	_check(player.position.distance_to(room.guardian.position) < 110, "real movement reaches the guardian retry interaction")
	_key(KEY_J, true)
	await _ticks(1)
	_key(KEY_J, false)
	_check(not _arrows().is_empty(), "real shot is still in flight just before the rematch")
	await _tap(KEY_E)
	_check(not room.trial_won and room.guardian.health == 5 and _arrows().is_empty(), "real E starts a clean rematch without old victory arrows")
	await _ticks(14)
	_check(room.guardian.health == 5, "old victory arrows cannot damage the new round")
	# Ownership boundary: another scene's player arrow is not this room's state.
	var outside: Node2D = load("res://bullet.tscn").instantiate()
	map.add_child(outside)
	outside.position = Vector2(-10000, -10000)
	outside.set_physics_process(false)
	room.exit()
	room.exit()
	await _ticks(3)
	_check(is_instance_valid(outside) and outside.get_parent() == map, "repeated exit preserves a projectile owned by the map")
	_check(_arrows().is_empty() and not room.active, "repeated cancellation remains safe and leaves the room clean")
	outside.queue_free()
	# The preceding victory is permanent, even after cancelling its rematch.
	# Establish a separate uncleared fixture for same-frame retry and death.
	map.world_state.erase("trial_cleared")
	map.world_state.erase("shortcut_open")
	map.enter_trial()
	await _ticks(5)
	_check(not room.trial_won and room.guardian.visible, "uncleared death fixture starts a live encounter")
	await _tap(KEY_J)
	_check(not _arrows().is_empty(), "new attack works after a cancelled rematch")
	room.exit()
	map.enter_trial()
	await _ticks(48)
	_check(room.active and not room.trial_won and room.guardian.visible and room.guardian.health == 5 and _arrows().is_empty(), "same-frame exit and re-entry cannot revive a queued-for-deletion arrow")
	# Death return uses the same cleanup. Produce actual enemy-bolt hits;
	# there is no damage-function call or health assignment in this fixture.
	var death_hits: Array[int] = []
	room.player_damaged.connect(func(hp: int): death_hits.append(hp))
	for i in 1200:
		if death_hits.size() >= 5: break
		await _ticks(1)
	print("BEFORE_LETHAL hits=", death_hits, " health=", room.health, " active=", room.active)
	_check(death_hits == [2,1,0,2,1] and room.revived, "actual bolts exercise first death, revival and final-life damage")
	var fired_on_lethal := false
	for i in 180:
		for shot in room._enemy_projectiles:
			if is_instance_valid(shot.node) and absf(shot.node.position.x-player.position.x) < 65 and room.invulnerability <= 0.0:
				# Shoot away from guardian, ensuring an arrow exists during return.
				player.facing = -1
				_key(KEY_J, true)
				fired_on_lethal = true
				break
		await _ticks(1)
		if not room.active: break
	_key(KEY_J, false)
	await _ticks(3)
	_check(fired_on_lethal and room.failed and death_hits == [2,1,0,2,1,0], "last real enemy bolt returns the player after a real outgoing shot")
	_check(_arrows().is_empty() and not player.controls_frozen, "death return removes outgoing arrows and restores playable controls")
	map.enter_trial()
	await _ticks(50)
	_check(room.health == 3 and not room.revived and room.guardian.health == 5, "retry after death resets both lives and has no ghost hit")
	room.exit()
	await _ticks(3)
	session.queue_free()
	await _ticks(3)
	print("STAGE6_PROJECTILE_BOUNDARIES checks=", checks, " failures=", failures)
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
