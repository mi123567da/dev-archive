extends SceneTree

const SESSION := preload("res://maps/painted_session.tscn")
const SUMMIT_INPUT := preload("integrated_campaign_test.gd").SummitInput
const SAVE := preload("res://maps/painted_save.gd")
const STATE := "east_lantern_lit"
const SLOT := "user://east_lantern_session_test.json"
const CUE := "east_lantern_lit"

var session: Node2D
var map: Node2D
var lantern: Node2D
var art: Node2D
var step: StaticBody2D
var bridge: Node
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var sandbox := OS.get_environment("PISHAN_STAGE6_TEST_APPDATA").replace("\\", "/")
	if sandbox.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(sandbox.to_lower() + "/"):
		push_error("Run with an isolated APPDATA and matching PISHAN_STAGE6_TEST_APPDATA")
		quit(2)
		return
	var mode := OS.get_cmdline_user_args()
	if mode.has("restore"):
		await _verify_restore()
	else:
		await _ignite_and_save()
	print("EAST_LANTERN_SESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _open_session() -> void:
	session = SESSION.instantiate()
	session.save_path = SLOT
	root.add_child(session)
	map = session.map
	lantern = map.get_node("EastLantern")
	art = lantern.get_node("WindLantern/LanternArt")
	step = lantern.get_node("ReturnStep") as StaticBody2D
	bridge = session.get_node("AudioBridge")

func _ignite_and_save() -> void:
	var old := {"progress": {"has_bow": true, "has_axe": true, "has_soul": true, "won": false}, "checkpoints": {"mountain": "bow", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {"sword_encounter_cleared": true}}
	_check(SAVE.write_save(old, SLOT), "write old version-1 fixture without lamp key")
	_open_session()
	await _ticks(2)
	session._continue_game()
	await _ticks(2)
	_check(map.has_bow and not step.visible and step.collision_layer == 0 and not _played_cue(), "old save loads bow and leaves lamp off silently")
	_check(step.is_in_group("walkable_platforms") and step.global_position == map.landmark_position("bow") + Vector2(-375, 270), "camera can find existing ReturnStep and its world position %s" % step.global_position)
	var target := lantern.get_node("WindLantern/ArrowTarget") as StaticBody2D
	var shots_before: int = map.player.shots_fired
	Input.action_press("shoot")
	await physics_frame
	await process_frame
	Input.action_release("shoot")
	for i in 45:
		if target.collision_layer == 0:
			break
		await process_frame
	_check(map.player.shots_fired == shots_before + 1 and target.collision_layer == 0, "one actual arrow from bow checkpoint hits and disables the target")
	target.hit()
	await _ticks(2)
	var flourish := _flourish()
	_check(is_instance_valid(flourish) and _played_cue(), "first target strike starts exactly one flourish and the registered sound")
	_check(SAVE.read_save(SLOT).data.world_state.get(STATE, false) and SAVE.read_save(SLOT).data.world_state.sword_encounter_cleared, "first strike persists lamp and unrelated campaign state")
	if not is_instance_valid(flourish):
		return
	await _check_pause(flourish, "journey menu", session._toggle_menu, session._toggle_menu)
	await _check_pause(flourish, "world map", session._open_map, session._back)
	await _check_pause(flourish, "controls settings", session._open_settings, session._back)
	await _check_pause(flourish, "sound settings", session._open_audio, session._back)
	session._toggle_menu()
	session._open_settings()
	session._back()
	await _check_pause(flourish, "return from settings to journey menu", func(): pass, session._back)
	session._open_map()
	session._open_settings()
	session._back()
	await _check_pause(flourish, "return from settings to world map", func(): pass, session._back)
	await _ticks(80)
	_check(not is_instance_valid(flourish) and art._light == 1.0, "flourish finishes after resuming and stays gone")
	var summit: Dictionary = SAVE.read_save(SLOT).data
	summit.checkpoints.mountain = "summit"
	map.apply_campaign(summit)
	await SUMMIT_INPUT.play(map, _physics_ticks, _check, session._ending)
	_check(map.won and session._ending.visible and map.central_split.opened, "summit completion still opens split and ending")
	var completed := SAVE.read_save(SLOT)
	_check(completed.ok and completed.data.progress.won and completed.data.world_state.get(STATE, false), "lamp and completion persisted in the same slot")
	session._ending.hide()
	session._save_and_title()
	await _ticks(2)
	var before_cancel := FileAccess.get_file_as_bytes(SLOT)
	session._confirm_new()
	_check(session._dialog.visible, "lit completed slot asks before replacement")
	session._dialog.canceled.emit()
	session._dialog.hide()
	_check(FileAccess.get_file_as_bytes(SLOT) == before_cancel, "cancel new journey leaves slot byte-for-byte unchanged")
	session._continue_game()
	_check(step.visible and step.collision_layer == 1 and art._light == 1.0 and _flourish() == null and not _played_cue(), "continue in same session restores lamp without replay")

func _verify_restore() -> void:
	_open_session()
	await _ticks(2)
	session._continue_game()
	_check(step.visible and step.collision_layer == 1 and art._light == 1.0, "fresh Godot process restores lit step and full light immediately")
	await _ticks(5)
	_check(_flourish() == null and not _played_cue(), "fresh Godot process does not replay sound or flourish")
	_check(map.won and map.central_split.opened and not session._ending.visible, "completed save restores open split without replaying ending")
	session._save_and_title()
	session._confirm_new()
	session._dialog.confirmed.emit()
	session._dialog.hide()
	_check(not map.has_bow and not map.won and not map.central_split.opened and not step.visible and step.collision_layer == 0 and art._light == 0.0, "confirmed new journey resets in-memory lamp, step and completion immediately")
	_check(SAVE.read_save(SLOT).ok and not SAVE.read_save(SLOT).data.world_state.has(STATE), "new journey removes lantern key from disk")
	await _ticks(3)
	_check(_flourish() == null and not _played_cue(), "confirmed new journey does not replay the cue")
	session._save_and_title()
	var bad := FileAccess.open(SLOT, FileAccess.WRITE)
	bad.store_string("{invalid json")
	bad.close()
	var bad_bytes := FileAccess.get_file_as_bytes(SLOT)
	await _replace_session()
	session._continue_game()
	session._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_check(session._title_open and not session.journey_initialized and FileAccess.get_file_as_bytes(SLOT) == bad_bytes, "bad slot stays on title and is not overwritten by continue or close")
	session._confirm_new()
	_check(session._dialog.visible and FileAccess.get_file_as_bytes(SLOT) == bad_bytes, "unreadable slot prompts for confirmation and preserves original bytes")
	session._dialog.confirmed.emit()
	session._dialog.hide()
	_check(session.journey_initialized and SAVE.read_save(SLOT).ok and not step.visible and not _played_cue(), "new journey recovers corrupt slot with an unlit lamp")
	var malformed := SAVE.read_save(SLOT).data as Dictionary
	malformed.progress.has_bow = true
	malformed.world_state[STATE] = "true"
	SAVE.write_save(malformed, SLOT)
	await _replace_session()
	session._continue_game()
	_check(map.has_bow and not step.visible and not _played_cue(), "invalid lamp field leaves a readable campaign unlit")

func _replace_session() -> void:
	session.queue_free()
	await process_frame
	_open_session()
	await _ticks(2)

func _check_pause(flourish: Node2D, label: String, open: Callable, close: Callable) -> void:
	open.call()
	var before := Vector3(art._wind_time, art._light, flourish._elapsed)
	await _ticks(5)
	_check(is_instance_valid(flourish) and Vector3(art._wind_time, art._light, flourish._elapsed) == before, "%s freezes lamp and flourish" % label)
	close.call()
	await _ticks(2)
	_check(art._wind_time > before.x and flourish._elapsed > before.z and flourish._elapsed < before.z + 0.12, "%s resumes the same instance from the paused time" % label)

func _flourish() -> Node2D:
	var found: Node2D
	for child in lantern.get_children():
		if child.get_script() == preload("res://maps/east_lantern/reward_flourish.gd") and not child.is_queued_for_deletion():
			if found != null:
				return null
			found = child
	return found

func _played_cue() -> bool:
	return bridge.audio._last.has(CUE)

func _ticks(count: int) -> void:
	for i in count:
		await process_frame

func _physics_ticks(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame

func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
	print("%s %s" % ["PASS" if condition else "FAIL", message])
