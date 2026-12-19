extends SceneTree
## Runtime guidance review. Position/progression fixtures are explicit; map and
## portal input, HUD refresh, item interaction and geometry are real game code.
var failures := 0
var session: Node2D
var map: Node2D
var render_view: SubViewport
var output_dir := ""
var graphical := false

func _initialize() -> void:
	root.unfocusable = true
	root.hide()
	call_deferred("_run")

func _run() -> void:
	print("USER_DATA_DIR=" + OS.get_user_data_dir())
	var expected_appdata := OS.get_environment("PISHAN_STAGE6_TEST_APPDATA").replace("\\", "/")
	var isolated: bool = not expected_appdata.is_empty() and OS.get_user_data_dir().replace("\\", "/").begins_with(expected_appdata + "/")
	_check(isolated, "all user data stays in this task's isolated run directory")
	if not isolated:
		quit(2)
		return
	graphical = DisplayServer.get_name() != "headless"
	if graphical:
		render_view = SubViewport.new()
		render_view.size = Vector2i(1280,720)
		render_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		render_view.gui_embed_subwindows = true
		root.add_child(render_view)
		output_dir = OS.get_user_data_dir() + "/guidance-captures/"
		DirAccess.make_dir_recursive_absolute(output_dir)
	session = preload("res://maps/painted_session.tscn").instantiate()
	session.save_path = "user://guidance_campaign.json"
	(render_view if graphical else root).add_child(session)
	await _settle(5)
	session._start_new()
	map = session.map
	await _settle(12)
	_check(session.journey_initialized and map.player.is_on_floor(), "new journey starts at the real grounded spawn")
	_check(map.current_destination() == "bow" and map.objective.text.contains("东峰"), "new-player objective names the first reachable item")
	await _capture("01-new-journey")
	var start: Vector2 = map.player.global_position
	_send_key(KEY_D, true)
	await _settle(36)
	_send_key(KEY_D, false)
	await _settle(8)
	_check(map.player.global_position.x > start.x + 100 and map.recoveries == 0, "fresh right movement follows the courtyard without recovery")
	await _press(KEY_M)
	_check(map.map_open and map.player.controls_frozen and _route_ends("bow"), "actual map key opens a paused route to the bow")
	await _capture("02-bow-route")
	await _press(KEY_M)
	_check(not map.map_open and not map.player.controls_frozen, "actual map key closes overview and restores play")
	map.has_bow = true
	map.has_axe = true
	map.has_soul = false
	map.player.can_shoot = true
	map._refresh_prompts()
	await _at("upper_portal", "mountain")
	await _press(KEY_E)
	await _settle(8)
	print("UNDERWORLD_OBJECTIVE=" + map.objective.text)
	_check(map.active_region == "underworld" and map.portal_transfers == 1, "actual interaction crosses from the mountain portal into the underworld")
	_check(map.current_destination() == "soul" and map.objective.text.contains("魂台") and not map.objective.text.contains("回山脚"), "inside underworld the objective leads onward to the soul altar instead of back to the mountain entrance")
	await _capture("03-underworld-objective")
	await _press(KEY_M)
	_check(_route_ends("soul") and map.overview_destination.text.contains("魂台"), "underworld map and objective select the soul altar")
	await _capture("04-soul-route")
	await _press(KEY_M)
	await _at("soul", "underworld")
	await _press(KEY_E)
	_check(map.has_soul and map.current_destination() == "underworld_portal", "actual altar interaction collects soul and selects return portal")
	_check(map.objective.text.contains("返回华山") and not map.objective.text.contains("登顶"), "underworld return objective describes the immediately reachable portal")
	await _at("underworld_portal", "underworld")
	await _press(KEY_E)
	await _settle(8)
	print("RETURNED_OBJECTIVE=" + map.objective.text)
	_check(map.active_region == "mountain" and map.portal_transfers == 2, "fresh interaction returns through the portal")
	_check(map.current_destination() == "summit" and map.objective.text.contains("登顶") and not map.objective.text.contains("幽冥归途"), "back on mountain objective directs ascent without asking for a second underworld return")
	await _capture("05-returned-to-mountain")
	# Soul can be collected before equipment; this is a supported reachable order.
	map.has_bow = false
	map.has_axe = false
	map.has_soul = true
	await _at("underworld_portal", "underworld")
	print("EARLY_SOUL_OBJECTIVE=" + map.objective.text)
	_check(map.current_destination() == "underworld_portal" and map.objective.text.contains("返回华山") and not map.objective.text.contains("登顶"), "early soul collection does not prematurely instruct summit completion")
	# Old completed progress may lack Stage3's split flag; no format changes.
	map.has_bow = true
	map.has_axe = true
	map.won = true
	map.central_split.set_open(false)
	await _at("spawn", "mountain")
	await _press(KEY_M)
	_check(map.current_destination() == "summit" and _route_ends("summit"), "legacy completed journey still guides to the summit when the central mountain is unopened")
	await _capture("06-legacy-summit-route")
	await _press(KEY_M)
	map.central_split.set_open(true)
	await _press(KEY_M)
	_check(map.current_destination().is_empty() and map.overview_route.points.is_empty(), "opened central mountain clears completed guidance for free exploration")
	await _press(KEY_M)
	# Stage5 input customization must still feed the map and nearby hints.
	map.won = false
	map.has_bow = false
	map.has_axe = false
	map.has_soul = false
	await _at("bow", "mountain")
	session._open_settings()
	session._capture("interact", "keyboard")
	await _press(KEY_R)
	_check(session.page == "settings" and map.player.controls_frozen and not map.has_bow and map.controls.prompt("interact") == "R", "settings capture binds R without interacting with the bow")
	session._back()
	await _settle(5)
	_check(session.page == "game" and not map.player.controls_frozen and not map.has_bow, "return from settings waits for fresh interaction input")
	_check(map.controls.prompt("interact") == "R" and map.hint.text.contains("R"), "nearby item hint tracks the configured interaction key")
	await _press(KEY_R)
	_check(map.has_bow, "rebound interaction key acquires the actual bow")
	# Match a normal window close so the final pickup cue drains before teardown.
	await session.prepare_exit()
	print("GUIDANCE_FAILURES=%d" % failures)
	session.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _at(key: String, region: String) -> void:
	print("FIXTURE landmark=%s region=%s bow=%s axe=%s soul=%s won=%s" % [key,region,map.has_bow,map.has_axe,map.has_soul,map.won])
	map.player.global_position = map.landmark_position(key) - Vector2(0,2)
	map.player.reset_air_jumps()
	map.active_region = region
	map.portal_cooldown = 0
	map.camera.reset_smoothing()
	await _settle(12)

func _route_ends(key: String) -> bool:
	var points: PackedVector2Array = map.overview_route.points
	return not points.is_empty() and points[-1].distance_to(map.landmark_position(key)) < 0.1

func _send_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	if graphical:
		render_view.push_input(event)

func _press(code: Key) -> void:
	_send_key(code, true)
	await _settle(2)
	_send_key(code, false)
	await _settle(3)

func _settle(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _capture(label: String) -> void:
	if not graphical:
		return
	await process_frame
	RenderingServer.force_draw(false)
	var image := render_view.get_texture().get_image()
	_check(image != null and not image.is_empty() and image.save_png(output_dir + label + ".png") == OK, "captured " + label)
	print("CAPTURE=" + output_dir + label + ".png")

func _check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
	print(("PASS: " if ok else "FAIL: ") + description)
