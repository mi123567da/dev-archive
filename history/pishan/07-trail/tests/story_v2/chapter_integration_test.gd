extends SceneTree
const SESSION := preload("res://maps/painted_session.tscn")
const SAVE := preload("res://maps/painted_save.gd")
const KEY := "chapter_v2_west_forge"
const PATH := "user://integration-campaign.json"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var home := OS.get_environment("PISHAN_STATE_TEST_APPDATA").replace("\\", "/")
	if home.is_empty() or not OS.get_user_data_dir().replace("\\", "/").begins_with(home + "/"):
		printerr("FAIL: needs isolated user directory")
		quit(2)
		return
	var session := SESSION.instantiate()
	session.save_path = PATH
	root.add_child(session)
	session._confirm_new()
	await _frames(5)
	var map: Node2D = session.map
	if not _has_property(map, "chapter_bridge"):
		printerr("Run this test in a copy with 02-shared-wiring.patch applied.")
		quit(1)
		return
	var bridge: Node = map.chapter_bridge
	bridge.enter()
	_check(not bridge.active, "forge chapter requires existing bow")
	map.has_bow = true
	map.player.can_shoot = true
	map.world_state["foreign_module_marker"] = 73
	map.player.position = map.landmark_position("forge") - Vector2(0, 2)
	await _frames(5)
	var interact := InputEventKey.new()
	interact.physical_keycode = KEY_E
	interact.keycode = KEY_E
	interact.pressed = true
	Input.parse_input_event(interact)
	await _frames(2)
	interact.pressed = false
	Input.parse_input_event(interact)
	await _frames(5)
	_check(bridge.active and map.session_paused and not map.has_axe, "real forge interaction opens chapter without granting axe")
	if not bridge.active:
		quit(1)
		return
	_check(bridge.chapter.controls == map.controls, "embedded chapter reuses campaign controls")
	session._toggle_menu()
	_check(not session._menu_open, "journey menu cannot overlap active chapter")
	var ch: Node2D = bridge.chapter
	# State-machine tests cover ordering; this test exercises host save wiring.
	for event in [["break_seal", ""], ["free_workers", ""], ["follow_aliang", ""], ["inspect_wedge", ""], ["take_beam", ""], ["install_beam", "left"], ["take_beam", ""]]:
		ch._act(event[0], event[1])
	var disk := SAVE.read_save(PATH)
	_check(disk.ok and disk.data.world_state[KEY].carrying and disk.data.world_state.foreign_module_marker == 73, "every step autosaves carrying timber and keeps foreign world_state")
	_check(disk.data.checkpoints.mountain == "forge", "embedded save uses existing safe forge landmark")
	bridge.leave()
	await _frames(3)
	_check(not bridge.active and not map.session_paused and map.visible, "return restores main map and player")
	map.apply_campaign(disk.data)
	bridge.enter()
	await _frames(3)
	ch = bridge.chapter
	_check(ch.state.carrying and ch.state.supports == ["left"], "campaign resume restores an unfinished timber delivery")
	for event in [["install_beam", "right"], ["take_wedge", ""], ["start_forge", ""], ["hammer", "hot"], ["hammer", "hot"], ["hammer", "hot"]]:
		ch._act(event[0], event[1])
	_check(not map.has_axe, "campaign axe reward waits for trial rock feedback")
	ch._act("test_axe")
	_check(map.has_axe and not map.has_soul and not map.won, "completion grants only axe and preserves later core story")
	disk = SAVE.read_save(PATH)
	_check(disk.ok and disk.data.progress.has_axe and disk.data.world_state[KEY].stage == "completed", "axe and completion persist in original campaign schema")
	bridge.leave()
	await _frames(3)
	_check(map.camera.is_current() and not map.player.controls_frozen, "main camera and controls restore after exit")
	map.apply_campaign(disk.data)
	_check(map.has_axe and map.world_state.foreign_module_marker == 73, "completed chapter survives apply_campaign")
	map.world_state.erase(KEY)
	bridge.enter()
	_check(not bridge.active and map.has_axe, "legacy axe-owning saves retain progress")
	print("CHAPTER_INTEGRATION_COUNTS checks=%d failures=%d" % [checks, failures])
	session.queue_free()
	await _frames(3)
	quit(1 if failures else 0)

func _has_property(object: Object, key: String) -> bool:
	for item in object.get_property_list():
		if item.name == key:
			return true
	return false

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
