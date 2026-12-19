extends SceneTree

const KEYS := {"brake": KEY_S, "move_left": KEY_A, "jump": KEY_SPACE, "interact": KEY_E, "shoot": KEY_J}

var failures := 0
var shots := 0
var events: Array[String] = []
var audio_events: Array[String] = []
var session: Node
var map: Node
var player: CharacterBody2D
var output := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var lower := "--lower-route" in args
	if not args.is_empty() and args[0] != "--lower-route":
		output = args[0]
	session = load(String(ProjectSettings.get_setting("application/run/main_scene"))).instantiate()
	session.save_path = "user://east_bow_bridge_test_%s.json" % OS.get_process_id()
	root.add_child(session)
	await _frames(4)
	session._start_new()
	await _frames(20)

	map = session.map
	player = map.player
	var mechanism := map.get_node_or_null("BowBridge") as Node2D
	if not _check(mechanism != null, "default map installs BowBridge"):
		quit(1)
		return
	var audio = session.get_node("AudioBridge").audio
	audio.sound_started.connect(func(id: String):
		if id.begins_with("east_drop_"):
			audio_events.append(id))
	var deck := mechanism.get_node("Deck") as StaticBody2D
	mechanism.lock_hit.connect(func(_at: Vector2): events.append("hit"))
	mechanism.bridge_settled.connect(func(_at: Vector2): events.append("settled"))
	player.bullet_fired.connect(func(_bullet: Node): shots += 1)
	player.global_position = map.landmark_position("bow") - Vector2(0, 2)
	player.reset_air_jumps()
	map.camera.reset_smoothing()
	await _frames(20)
	await _hold("shoot", 1)
	_check(shots == 0 and deck.collision_layer == 0, "fresh save has no bow or deck")
	await _hold("interact", 2)
	await _frames(12)
	_check(map.has_bow and player.is_on_floor(), "pick up bow using interact")

	await _hold("move_left", 1)
	await _hold("jump", 2)
	# Compare the exact same forward jump with and without air braking.
	if not lower:
		_key("brake", true)
	await _frames(7)
	await _hold("shoot", 2)
	await _frames(44)
	if not lower:
		_key("brake", false)
	await _frames(391)
	_check(shots == 1 and events.is_empty() and deck.collision_layer == 0, "airborne arrow misses the lock and retry remains available")
	print("LAND ",player.global_position," hud=",session.hud_hint.text)
	if lower:
		_check(map.standing_body()==map.bodies.get("repair_flight_027") and session.hud_hint.text.contains("旧路"), "free jump lands below the bridge and explains the alternative")
	else:
		_check(player.is_on_floor() and session.hud_hint.text.contains("金锁"), "settle on the terrace and show the lock prompt")
	await _capture("01-阵眼与吊桥")
	var aim_event := InputEventMouseMotion.new()
	aim_event.position = root.get_final_transform()*mechanism._lock.get_global_transform_with_canvas().origin
	aim_event.global_position = aim_event.position
	Input.parse_input_event(aim_event)
	Input.flush_buffered_events()
	await _hold("shoot", 63)
	for frame in 75:
		if not events.is_empty():
			break
		await _frames(1)
	_check(shots == 2 and events == ["hit"] and deck.collision_layer == 0, "left-facing arrow hits lock while deck stays non-solid")
	await _frames(19)
	await _capture("02-锁断桥落")
	await _frames(70)
	_check(events == ["hit", "settled"] and deck.collision_layer == 1, "settled signal follows hit and enables deck")
	_check(audio_events == ["east_drop_chain_snap", "east_drop_hinge_turn", "east_drop_ground_contact"], "audio bridge plays the three authored cues in order")
	var save := preload("res://maps/painted_save.gd").read_save(session.save_path)
	_check(save.ok and save.data.world_state.get("east_bow_bridge_open") == true, "settled bridge is written to campaign save")
	var deck_frames := 0
	var initial_recoveries: int = map.recoveries
	_key("move_left", true)
	for frame in 350:
		await _frames(1)
		if map.standing_body() == deck:
			deck_frames += 1
			if deck_frames == 82:
				await _capture("03-踏过木桥")
		if player.global_position.x <= map.pixel_to_world([1455,223]).x:
			break
	_key("move_left", false)
	await _frames(6)
	var reached: bool = player.global_position.x <= map.pixel_to_world([1455,223]).x and player.is_on_floor() and map.standing_body() == map.bodies.get("repair_landing_026") and map.recoveries == initial_recoveries
	if lower:
		_check(deck_frames == 0 and reached, "walk on the lower road to the far bank without using the deck or recovery")
	else:
		_check(deck_frames > 90 and reached, "walk across deck to far bank without jump or recovery")
	print("far bank: ", player.global_position, " body=", map.standing_body(), " deck_frames=", deck_frames)
	await _capture("04-走到对岸")
	player.global_position = map.landmark_position("upper_portal") - Vector2(0, 2)
	player.reset_air_jumps()
	await _frames(50)
	await _hold("interact", 2)
	_check(map.active_region == "underworld" and deck.collision_layer == 1, "enter the underworld using the ordinary portal input")
	await _frames(55)
	await _hold("interact", 2)
	_check(map.active_region == "mountain" and deck.collision_layer == 1, "return through the portal with bridge settled")
	map.apply_campaign(save.data)
	await _frames(10)
	_check(map.active_region == "mountain" and deck.collision_layer == 1 and events.size() == 2 and audio_events.size() == 3, "restore settled bridge without replaying audio cues")
	var old_save: Dictionary = save.data.duplicate(true)
	old_save.world_state.erase("east_bow_bridge_open")
	map.apply_campaign(old_save)
	await _frames(8)
	_check(map.has_bow and player.can_shoot and deck.collision_layer == 0 and events.size() == 2, "pre-bridge save loads with old progress and a locked optional bridge")
	if audio.has_method("drain_for_exit"):
		await audio.drain_for_exit()
	var session_save_path: String = session.save_path
	session.queue_free()
	await _frames(5)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(session_save_path))
	quit(0 if failures == 0 else 1)

func _hold(action: String, frames: int) -> void:
	_key(action, true)
	await _frames(frames)
	_key(action, false)
	await _frames(1)

func _key(action: String, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEYS[action]
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame

func _capture(file_name: String) -> void:
	if output.is_empty():
		return
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(output.path_join(file_name + ".png")) == OK, "capture " + file_name)

func _check(ok: bool, description: String) -> bool:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1
	return ok
