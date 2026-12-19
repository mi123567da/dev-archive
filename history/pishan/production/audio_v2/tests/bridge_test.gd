extends SceneTree
const PLAYABLE := preload("res://audio_v2/playable.tscn")
var failures := 0
var checks := 0
var events: Array[String] = []
var game: Node
func _initialize() -> void:
	run.call_deferred()
func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: " + label)
	else:
		failures += 1
		printerr("FAIL: " + label)
func frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame
func run() -> void:
	game = PLAYABLE.instantiate()
	root.add_child(game)
	var map: Node = game.session.map
	var bridge: Node = game.bridge
	bridge.audio.sound_started.connect(func(id: String): events.append(id))
	await frames(8)
	check(bridge.audio.paused, "existing title pause reaches audio")
	game.session._confirm_new()
	if game.session._dialog.visible:
		game.session._dialog.confirmed.emit()
		game.session._dialog.hide()
	map.controls._restore_defaults()
	await frames(15)
	check(not bridge.audio.paused, "starting game resumes audio")
	Input.action_press("move_right")
	await frames(25)
	Input.action_release("move_right")
	check(events.has("footstep"), "real horizontal movement produces footsteps")
	Input.action_press("jump")
	await frames(1)
	Input.action_release("jump")
	await frames(22)
	Input.action_press("jump")
	await frames(1)
	Input.action_release("jump")
	await frames(100)
	check(events.count("jump") >= 2, "real jump and air-jump both play")
	check(events.has("land"), "real physics landing plays impact")
	map.player.can_shoot = true
	Input.action_press("shoot")
	await frames(12)
	Input.action_release("shoot")
	check(events.has("bow"), "existing bullet_fired signal plays bow")
	Input.action_press("interact")
	await frames(1)
	Input.action_release("interact")
	await frames(2)
	check(events.has("interact"), "existing interaction input plays UI cue")
	map._transfer_portal("upper_portal")
	await frames(3)
	check(events.has("teleport") and bridge.audio.region == "underworld", "real portal transfer switches ambience and cue")
	map.set_map_open(true)
	await frames(3)
	check(bridge.audio.paused, "map overview suspends audio")
	map.set_map_open(false)
	await frames(3)
	check(not bridge.audio.paused, "closing overview resumes audio")
	map.trial.player_damaged.emit(2)
	await frames(2)
	check(events.has("hurt"), "trial damage signal reaches audio")
	check(bridge.notify_weapon_hit("sword"), "sword confirmed-hit API plays")
	check(bridge.notify_weapon_hit("axe"), "axe confirmed-hit API plays")
	check(not bridge.notify_weapon_hit("unknown"), "unknown weapon does not invent an event")
	map.won = true
	await frames(3)
	check(events.has("victory"), "campaign victory state plays completion cue")
	var before: int = events.count("victory")
	await frames(5)
	check(events.count("victory") == before, "victory state plays once")
	game.queue_free()
	await frames(2)
	await create_timer(.2).timeout
	check(AudioServer.get_bus_index("PishanV2_Master") == -1, "scene unload releases audio buses")
	print("AUDIO_BRIDGE checks=%d failures=%d events=%s" % [checks,failures,events])
	quit(0 if failures == 0 else 1)
