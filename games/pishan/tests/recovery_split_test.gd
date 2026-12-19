extends SceneTree
const SESSION := preload("res://maps/painted_session.tscn")
const SUMMIT_INPUT := preload("integrated_campaign_test.gd").SummitInput
var session: Node2D
var map: Node2D
var player: CharacterBody2D
var failures := 0
var path := "user://split_" + str(Time.get_ticks_usec()) + ".json"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	session = SESSION.instantiate()
	session.save_path = path
	root.add_child(session)
	await _ticks(6)
	session._start_new()
	map = session.map
	player = map.player
	await _ticks(12)
	_check(player.is_on_floor(), "fresh spawn remains grounded below sealed mountain")
	_check(not map.central_split.opened and _shaft_blocked(), "central mountain has real solid collision before opening")
	_check(map.central_split.overview_status.text.contains("封闭"), "overview marks closed physical shaft")
	var start: Vector2 = player.global_position
	var spawn_resets: int = map.recoveries
	var spawn_transfers: int = map.portal_transfers
	Input.action_press("jump")
	await _ticks(5)
	Input.action_release("jump")
	Input.action_press("move_up")
	await _ticks(80)
	Input.action_release("move_up")
	_check(player.global_position.y > 503*map.map_scale and not map.central_split.opened, "jump and up cannot enter sealed central route from below")
	await _ticks(20)
	await _return_on_foot(start, "spawn", spawn_resets, spawn_transfers)
	_check(player.is_on_floor() and player.global_position.distance_to(start)<8, "blocked attempt returns to playable spawn without soft lock")
	for flags in [[false,false,false],[true,false,false],[true,false,true],[true,true,false],[false,true,true]]:
		_fixture(flags, "summit", {"shortcut_open":true,"trial_cleared":true})
		await _ticks(10)
		await _attempt_strike()
		_check(not map.central_split.opened and not map.won and not player.controls_frozen, "insufficient progress %s fails without opening or freezing" % [flags])
	_check(_shaft_blocked(), "trial shortcut flag never removes central collision")
	_fixture([true,true,true], "spawn")
	await _ticks(10)
	await _attempt_strike()
	_check(not map.central_split.opened, "all abilities at wrong location cannot split mountain")
	_fixture([true,true,true], "summit")
	await _ticks(10)
	var summit_start := player.global_position
	var summit_resets: int = map.recoveries
	var summit_transfers: int = map.portal_transfers
	Input.action_press("jump")
	await _ticks(4)
	Input.action_release("jump")
	_check(not player.is_on_floor() and map.nearby_landmark() == "summit", "jump leaves the summit floor within striking distance")
	await _attempt_strike()
	_check(not map.central_split.opened, "airborne near summit cannot trigger downward strike")
	await _return_on_foot(summit_start, "summit", summit_resets, summit_transfers)
	await _attempt_strike(true)
	_check(not map.central_split.opened and player.is_on_floor() and map.nearby_landmark() == "summit",
		"stopping after a moving summit swing does not turn it into a grounded strike")
	await SUMMIT_INPUT.play(map, _ticks, _check, session._ending)
	_check(map.won and map.central_split.opened, "grounded summit interaction with complete progress opens central mountain")
	_check(not _shaft_blocked(), "actual vertical collision corridor is clear after opening")
	_check(map.central_split.overview_status.text.contains("已贯通"), "overview changes with physical collision")
	_check(session._ending.visible and player.controls_frozen, "opening uses existing ending pause")
	var saved: Dictionary = session.SAVE.read_save(path)
	_check(saved.ok and saved.data.world_state.get("central_split_open",false), "opening persists independent central state")
	_check(not saved.data.world_state.get("shortcut_open",false), "central opening does not forge optional trial completion")
	session._ending.hide()
	await _ticks(4)
	_check(not player.controls_frozen, "ending dismissal restores exploration")
	# Instantiate a fresh session to exercise persistence, not only same-object state.
	session.queue_free()
	await _ticks(3)
	session = SESSION.instantiate()
	session.save_path = path
	root.add_child(session)
	await _ticks(6)
	session._continue_game()
	map = session.map
	player = map.player
	await _ticks(10)
	_check(map.won and map.central_split.opened and not _shaft_blocked(), "fresh session load restores open physical geometry")
	_check(player.is_on_floor() and not player.controls_frozen, "saved summit checkpoint loads on safe ground")
	var resets: int = map.recoveries
	await _walk_to(782*map.map_scale)
	_check(map.central_split.contains_player(), "walk from actual summit ledge reaches upper fissure mouth")
	var hover: Vector2 = player.global_position
	await _ticks(50)
	_check(player.global_position.distance_to(hover)<2, "neutral input hovers inside opened fissure")
	map.set_map_open(true)
	Input.action_press("move_down")
	await _ticks(30)
	_check(player.global_position.distance_to(hover)<2, "map pause stops fissure movement")
	Input.action_release("move_down")
	map.set_map_open(false)
	await _ticks(3)
	Input.action_press("move_down")
	for frame in 520:
		await _ticks(1)
		if player.global_position.y > 523*map.map_scale:
			break
	Input.action_release("move_down")
	await _ticks(4)
	_check(player.global_position.distance_to(map.landmark_position("spawn"))<22, "continuous descent reaches actual mountain-foot entrance")
	_check(map.recoveries == resets, "descent uses physical movement without recovery or teleport")
	Input.action_press("move_up")
	for frame in 520:
		await _ticks(1)
		if player.global_position.y < 100*map.map_scale:
			break
	Input.action_release("move_up")
	_check(player.global_position.y < 102*map.map_scale, "continuous ascent returns to upper mouth")
	await _walk_to(1000*map.map_scale)
	await _ticks(12)
	_check(player.is_on_floor() and player.global_position.distance_to(map.landmark_position("summit"))<15, "exit fissure onto summit and return along actual ledge")
	_check(map.recoveries == resets, "full up-down round trip never assigns intermediate positions or recovers")
	# Controlled fall setup is separate from the preceding continuous trip.
	player.global_position.y = 600*map.map_scale + 120
	player.velocity = Vector2(100,900)
	await _ticks(12)
	_check(map.recoveries == resets+1 and player.is_on_floor() and map.central_split.opened, "fall recovery remains safe with shortcut open")
	player.global_position = map.landmark_position("upper_portal") - Vector2(0,2)
	player.reset_air_jumps()
	await _ticks(60)
	await _interact()
	await _ticks(60)
	_check(map.active_region == "underworld" and player.is_on_floor(), "existing lower-world portal remains usable after split")
	Input.action_press("move_up")
	await _ticks(2)
	Input.action_release("move_up")
	await _ticks(12)
	_check(map.active_region == "mountain" and player.is_on_floor() and map.central_split.opened, "return portal lands safely and preserves split state")
	await _walk_to(782*map.map_scale)
	await _ticks(8)
	_check(map.central_split.contains_player() and player.global_position.distance_to(map.landmark_position("spawn"))<30, "walk from return portal back into the actual lower shortcut entrance")
	session._save_and_title()
	session._confirm_new()
	await _ticks(2)
	session._dialog.canceled.emit()
	session._dialog.hide()
	_check(not session._confirming_new and map.central_split.opened, "cancel restart preserves central state")
	session._confirm_new()
	await _ticks(2)
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await _ticks(12)
	_check(not map.central_split.opened and _shaft_blocked(), "confirmed new journey restores sealed collision")
	_check(not map.won and not map.has_axe and not player.controls_frozen and player.is_on_floor(), "restart returns to playable fresh foothill")
	_check(not session.SAVE.read_save(path).data.world_state.get("central_split_open",false), "restart persists cleared central state")
	_fixture([true,true,true], "summit", {}, true)
	await _ticks(8)
	_check(not map.central_split.opened, "legacy completed save without central state keeps mountain closed")
	await SUMMIT_INPUT.strike(map, _ticks, _check)
	_check(not session._ending.visible, "opening the split for a legacy winner does not replay the ending")
	_check(map.central_split.opened and session.SAVE.read_save(path).data.world_state.get("central_split_open",false), "legacy winner can unlock and save central route without replaying story")
	_fixture([false,false,false], "spawn", {"central_split_open":true})
	await _ticks(8)
	_check(not map.central_split.opened and _shaft_blocked(), "inconsistent progress cannot load an unauthorized open route")
	print("Central split failures: %d" % failures)
	# The fixture owns the active audio scene; release it before ending the tree.
	var bridge = session.get_node_or_null("AudioBridge")
	if bridge != null:
		bridge.audio.stop_scene()
		bridge.set_physics_process(false)
	session.queue_free()
	await create_timer(0.12).timeout
	await _ticks(3)
	quit(0 if failures == 0 else 1)

func _fixture(flags: Array, key: String, state: Dictionary = {}, completed: bool = false) -> void:
	map.apply_campaign({"progress":{"has_bow":flags[0],"has_axe":flags[1],"has_soul":flags[2],"won":completed},"checkpoints":{"mountain":key,"underworld":"underworld_portal"},"active_region":"mountain","world_state":state})
	session._ending_shown = completed

func _shaft_blocked() -> bool:
	var query := PhysicsRayQueryParameters2D.create(Vector2(782,96)*map.map_scale, Vector2(782,521)*map.map_scale, 1, [player.get_rid()])
	return not map.get_world_2d().direct_space_state.intersect_ray(query).is_empty()

# A neutral jump carries forward. Keep the unassisted landing, then walk back
# with ordinary directional input before testing the next landmark interaction.
func _return_on_foot(origin: Vector2, landmark: String, resets: int, transfers: int) -> void:
	var landing := player.global_position
	_check(player.is_on_floor() and not player.controls_frozen and map.standing_body() != null
		and landing.x > origin.x + 8.0 and _shaft_blocked() and not map.central_split.opened,
		landmark + " forward jump lands on solid ground with the shaft still sealed")
	# Approach spawn from the left to keep the original right-facing summit jump.
	if landmark == "spawn":
		await _walk_to(origin.x - 16.0)
	await _walk_to(origin.x)
	await _ticks(2)
	# From the right, walking beneath the one-way summit ledge leaves us
	# on the lower rock. Jump through the ledge and brake in air to stay on it.
	if landmark == "summit" and player.global_position.y > origin.y + 8.0:
		for frame in 60:
			if player.is_on_floor():
				break
			await _ticks(1)
		_check(player.is_on_floor() and not map.can_strike_summit(),
			"standing below the summit ledge cannot authorize the strike")
		var note:String = map._summit_hint()
		_check(note.contains("岩台下方") and note.contains(map.controls.prompt("jump")) and note.contains(map.controls.prompt("move_down")),
			"lower rock explains jump first and brake in the air with current bindings")
		Input.action_press("jump")
		await _ticks(1)
		Input.action_release("jump")
		Input.action_press("move_down")
		for frame in 90:
			await _ticks(1)
			if player.is_on_floor():
				break
		Input.action_release("move_down")
		await _walk_to(origin.x)
		await _ticks(2)
		_check(not map._summit_hint().contains("岩台下方"),"upper rock removes the recovery hint")
	_check(player.is_on_floor() and not player.controls_frozen and is_zero_approx(player.velocity.x)
		and player.global_position.distance_to(origin) < 8.0 and map.nearby_landmark() == landmark
		and map.recoveries == resets and map.portal_transfers == transfers,
		landmark + " returns on foot without recovery or transfer")

func _walk_to(x: float) -> void:
	for frame in 340:
		var dx := x - player.global_position.x
		if absf(dx)<7:
			break
		Input.action_press("move_right" if dx>0 else "move_left")
		await _ticks(1)
	Input.action_release("move_right")
	Input.action_release("move_left")

func _attempt_strike(walking: bool = false) -> void:
	var axe: Node2D = player.weapons_v2
	var swings: int = axe.attack_count
	if walking:
		Input.action_press("move_right", 0.25)
	var pressed: bool = await SUMMIT_INPUT.tap(&"axe_attack", _ticks)
	if walking:
		Input.action_release("move_right")
		_check(player.is_on_floor() and player.velocity.x > 5.0 and map.nearby_landmark() == "summit",
			"the axe starts while walking on the summit platform")
	_check(pressed and axe.attack_count == swings + int(map.has_axe), "bound axe input starts a swing only with an acquired axe")
	for frame in 90:
		await _ticks(1)
		if player.is_on_floor() and axe.phase == "idle" and axe.cooldown <= 0.0:
			break
	_check(not map.won and not session._ending.visible, "invalid strike cannot rescue mother or queue an ending on landing")

func _interact() -> void:
	Input.action_press("interact")
	await _ticks(2)
	Input.action_release("interact")
	await _ticks(2)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: " + label)
	else:
		failures += 1
		printerr("FAIL: " + label + " pos=" + str(player.global_position/map.map_scale))
