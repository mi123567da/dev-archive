extends SceneTree
const WEST_FORGE_INPUT := preload("west_forge_input.gd")
const SCENE := preload("res://maps/painted_map.tscn")
var failures := 0
var report_lines: PackedStringArray = []
var session: Node2D
var map: Node2D
var player: CharacterBody2D
var validated_hash := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	map = SCENE.instantiate()
	root.add_child(map)
	await _settle(12)
	player = map.get("player")
	validated_hash = map.collision_source_sha256
	report_lines.append("collision_json_sha256="+validated_hash)
	if player == null:
		_check(false,"painted scene exposes the existing player")
		_finish()
		return
	_check(player.is_on_floor(),"original-image entrance starts on traced solid ground")
	_check(not map.collision_overlay.visible,"normal play hides collision debug paint")
	_check(map.bodies.size() >= 20,"a substantial map uses independently traced physical solids")
	var thin_floors: Array = []
	for body in map.bodies.values():
		if body.get_meta("one_way",true) and not String(body.name).begins_with("repair_"): thin_floors.append(body.name)
	_check(thin_floors.is_empty(),"original traced rocks remain solid; only visible repair stairs permit ascent from below: invalid=%s" % [thin_floors])
	var initial := player.global_position
	map.set_map_open(true)
	Input.action_press("move_right")
	await _settle(8)
	_check(player.global_position.distance_to(initial)<0.1,"original-image overview pauses movement")
	Input.action_release("move_right")
	map.set_map_open(false)
	map.controls._open_menu()
	await _settle(3)
	_check(player.controls_frozen,"existing configurable controls menu pauses this scene")
	map.controls._close_menu()
	await _settle(3)
	await _modal_regression()
	if not OS.get_cmdline_user_args().is_empty() and OS.get_cmdline_user_args()[0] == "firstjump":
		await _first_jump_trial()
		_finish()
		return
	for route in map.map_data.get("main_route",[]):
		if not OS.get_cmdline_user_args().is_empty() and String(route.id) != OS.get_cmdline_user_args()[0]:
			continue
		await _traverse(route,"main")
	for route in map.map_data.get("branch_paths",[]):
		if not OS.get_cmdline_user_args().is_empty() and String(route.id) != OS.get_cmdline_user_args()[0]:
			continue
		await _traverse(route,"branch")
	# Transfers are the only permitted teleport during navigation.
	player.global_position = map.landmark_position("upper_portal") - Vector2(0,2)
	player.reset_air_jumps()
	map.active_region = "mountain"
	await _settle(6)
	await _settle(55)
	var transfers_before: int = map.portal_transfers
	Input.action_press("interact")
	await _settle(2)
	Input.action_release("interact")
	await _settle(55)
	_check(map.active_region == "underworld" and player.is_on_floor(),"upper portal lands on the actual underworld portal platform")
	Input.action_press("move_up")
	await _settle(2)
	Input.action_release("move_up")
	await _settle(8)
	_check(map.active_region == "mountain" and player.is_on_floor() and map.portal_transfers == transfers_before+2,"underworld portal returns using real configurable input")
	if OS.get_cmdline_user_args().is_empty() or OS.get_cmdline_user_args()[0] == "story":
		await _continuous_story()
	_finish()

func _first_jump_trial() -> void:
	var takeoff_x := 868.0
	if OS.get_cmdline_user_args().size() > 1:
		takeoff_x = OS.get_cmdline_user_args()[1].to_float()
	var reset_count: int = map.recoveries
	if not await _navigate(Vector2(takeoff_x,515)*map.map_scale,"walk","central_lower_main","trial_takeoff",reset_count): return
	if not await _navigate(Vector2(909,489)*map.map_scale,"jump","central_main_landing","trial_early_jump",reset_count,{"air_jump_frame":22,"horizontal_delay_frames":18}): return
	if not await _navigate(Vector2(931,485)*map.map_scale,"walk","central_main_landing","trial_landing_walk",reset_count): return
	_check(true,"early double jump and landing walk retain solid support on the pictured stair upper face")
func _modal_regression() -> void:
	var controls: Node = map.controls
	controls.settings_path = "user://painted-map-modal-test.cfg"
	controls._restore_defaults()
	_check(not map.debug_collision and not map.collision_overlay.visible and not map.overview_overlay.visible,"F2 developer collision overlays start hidden in both views")
	map.set_map_open(true)
	controls._open_menu()
	await _settle(2)
	_check(map.map_open and controls.settings_open and player.controls_frozen,"settings can stack over original-image map while preserving the pause")
	var map_event := InputEventKey.new()
	map_event.physical_keycode = KEY_M
	map_event.pressed = true
	Input.parse_input_event(map_event)
	await _settle(2)
	map_event.pressed = false
	Input.parse_input_event(map_event)
	_check(map.map_open,"map key cannot close the original-image map while settings are open")
	controls._close_menu()
	await _settle(2)
	_check(map.map_open and player.controls_frozen,"closing settings keeps the remaining map overlay paused")
	map.set_map_open(false)
	await _settle(2)
	_check(not player.controls_frozen,"closing the final overlay restores native player controls")
	player.global_position = map.landmark_position("upper_portal")-Vector2(0,2)
	player.reset_air_jumps()
	map.active_region = "mountain"
	await _settle(6)
	controls._open_menu()
	(controls._key_buttons["move_up"] as Button).pressed.emit()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await _settle(2)
	click.pressed = false
	Input.parse_input_event(click)
	await _settle(2)
	_check(controls.prompt("move_up") == "鼠标左键","portal direction can use the settings completion mouse button")
	var close_button: Button
	for node in controls._panel.find_children("*","Button",true,false):
		if (node as Button).text.contains("完成"):
			close_button = node
			break
	var transfer_count: int = map.portal_transfers
	Input.action_press("move_up")
	close_button.pressed.emit()
	await _settle(2)
	_check(not controls.consume_world_input_suppression(),"painted scene consumes the modal one-shot suppression")
	_check(map.portal_transfers == transfer_count and map.active_region == "mountain","closing settings at the portal does not leak the mapped completion click into a transfer")
	_check(not Input.is_action_pressed("move_up"),"modal close releases the rebound portal direction")
	var after_close_count: int = map.portal_transfers
	Input.action_press("move_up")
	await _settle(2)
	Input.action_release("move_up")
	_check(map.portal_transfers == after_close_count+1 and map.active_region == "underworld","a subsequent fresh portal press still transfers normally")
	await _settle(55)
	await _fall_recovery_regression("underworld")
	await _interact_now()
	await _settle(5)
	await _fall_recovery_regression("mountain")
	_release()
	controls._restore_defaults()
	pass # Keep isolated evidence fixture.
	player.global_position = map.landmark_position("spawn")-Vector2(0,2)
	player.reset_air_jumps()
	map.active_region = "mountain"
	await _settle(6)
func _fall_recovery_regression(region: String) -> void:
	_release()
	var expected: Vector2 = map.checkpoint_positions[region]
	var recovery_count: int = map.recoveries
	# Isolated failure setup; continuous traversal never assigns a position.
	player.global_position.y = (600.0 * map.map_scale if region == "mountain" else map.image_size.y * map.map_scale + 80.0) + 120.0
	player.velocity = Vector2(160,900)
	await _settle(12)
	_check(map.recoveries == recovery_count+1,"%s fall returns once to its nearest safe landmark" % region)
	_check(map.active_region == region and player.is_on_floor() and player.global_position.distance_to(expected)<8,"%s fall recovery lands on its own traced platform without stale cross-region contacts" % region)
	_check(player.jumps_used == 0 and float(player.get("_wall_cling_time")) == 0.0,"%s recovery clears air jumps and temporary wall state" % region)
func _traverse(route: Dictionary, category: String) -> void:
	var waypoints: Array = route.get("waypoints",[])
	if waypoints.size() < 2:
		_check(false,"%s route %s contains physical navigation waypoints" % [category,route.get("id","")])
		return
	_release()
	var first: Dictionary = waypoints[0]
	player.global_position = map.pixel_to_world(first.pos) - Vector2(0,2)
	player.reset_air_jumps()
	map.active_region = String(route.get("region","mountain"))
	await _settle(8)
	_check(player.is_on_floor(),"%s starts grounded at its isolated route entrance" % route.id)
	var recoveries_before: int = map.recoveries
	for index in range(1,waypoints.size()):
		var waypoint: Dictionary = waypoints[index]
		var target: Vector2 = map.pixel_to_world(waypoint.pos)
		if not await _navigate(target,String(waypoint.get("action","walk")),String(waypoint.get("surface_id","")),String(route.id)+":"+str(index),recoveries_before,waypoint):
			return
	_check(map.recoveries == recoveries_before,"%s traversed without fall resets or intermediate position assignments" % route.id)

func _navigate(target: Vector2, action: String, surface: String, tag: String, recoveries_before: int, options: Dictionary = {}) -> bool:
	var jump_frames := 0
	var previous := player.global_position
	var stall := 0
	var inputs := 0
	var ground_distance := 0.0
	var air_distance := 0.0
	var last_position := player.global_position
	for frame in 1200:
		var movement := player.global_position.distance_to(last_position)
		if player.is_on_floor():
			ground_distance += movement
		else:
			air_distance += movement
		last_position = player.global_position
		Input.action_release("move_left")
		Input.action_release("move_right")
		if not OS.get_cmdline_user_args().is_empty() and (frame % 120 == 0 or (OS.get_cmdline_user_args()[0] == "firstjump" and frame < 120 and frame % 12 == 0)):
			var contacts: Array = []
			for hit_index in player.get_slide_collision_count():
				var hit := player.get_slide_collision(hit_index)
				contacts.append([hit.get_collider().name,hit.get_normal(),hit.get_position()/map.map_scale])
			print("TRACE %s f=%d pos=%s vel=%s floor=%s wall=%s jumps=%s contact=%s" % [tag,frame,player.global_position/map.map_scale,player.velocity,player.is_on_floor(),player.get("_wall_cling_time"),player.jumps_used,contacts])
		var dx := target.x - player.global_position.x
		var dy := target.y - player.global_position.y
		if frame >= int(options.get("horizontal_delay_frames",0)) and (absf(dx) > 8 or dy < -25):
			Input.action_press("move_right" if dx > 0 else "move_left")
		if frame % 12 == 0:
			stall = stall+1 if player.global_position.distance_to(previous)<12 else 0
			previous = player.global_position
		var body: StaticBody2D = map.standing_body()
		var correct_surface := body != null and (surface.is_empty() or String(body.get_meta("platform_id","")) == surface)
		var approach_flight := false
		if body != null:
			for endpoint in body.get_meta("platform_points",PackedVector2Array()):
				if endpoint.distance_to(target)<35: approach_flight = true
		if player.is_on_floor() and dy > 24 and absf(dx)<50 and not correct_surface and not approach_flight:
			if body != null and bool(body.get_meta("drop_through",false)):
				Input.action_press("move_down")
				if frame % 8 == 0: Input.action_press("jump")
				else: Input.action_release("jump")
				await _settle(1)
				continue
			if absf(dx)<50:
				Input.action_release("move_left")
				Input.action_release("move_right")
				Input.action_press("move_right" if dx < 0 else "move_left")
		Input.action_release("move_down")
		if player.is_on_floor() and player.global_position.distance_to(target) < 24 and correct_surface:
			_release()
			if action == "interact":
				Input.action_press("interact")
				await _settle(2)
				Input.action_release("interact")
			report_lines.append("PASS %s action=%s input_jumps=%d ground_distance=%.1f air_distance=%.1f position=%s surface=%s" % [tag,action,inputs,ground_distance,air_distance,player.global_position,surface])
			return true
		if jump_frames > 0:
			jump_frames -= 1
			if jump_frames <= 2:
				Input.action_release("jump")
		else:
			Input.action_release("jump")
		if jump_frames == 0:
			var wall_window := float(player.get("_wall_cling_time")) > 0.03
			# A stalled descent must be allowed to land. Repeated jumps above a
			# lower target kept the driver airborne forever, hiding route issues.
			var needs_jump := ((stall >= 2 or frame == 0) and player.is_on_floor() and (dy < -20 or (stall >= 2 and absf(dx)>50)) and not options.has("air_jump_frame")) or (action in ["jump","wall_jump"] and frame == 0)
			var needs_air_jump := not options.has("air_jump_frame") and action in ["jump","wall_jump"] and not player.is_on_floor() and player.velocity.y > -60 and int(player.jumps_used)<2 and (dy < -20 or absf(dx)>55)
			var timed_air_jump := options.has("air_jump_frame") and frame == int(options.air_jump_frame) and int(player.jumps_used)<2
			if needs_jump or needs_air_jump or timed_air_jump or (wall_window and dy < -15 and not options.has("air_jump_frame")):
				Input.action_press("jump")
				jump_frames = 4
				inputs += 1
				stall = 0
		await _settle(1)
		if map.recoveries != recoveries_before:
			break
	_release()
	_check(false,"%s failed target=%s actual=%s floor=%s expected_surface=%s action=%s recoveries=%d contacts=%s" % [tag,target,player.global_position,player.is_on_floor(),surface,action,map.recoveries-recoveries_before,_contact_summary()])
	return false

func _contact_summary() -> Array:
	var result: Array = []
	for index in player.get_slide_collision_count():
		var hit := player.get_slide_collision(index)
		result.append([hit.get_collider().name,hit.get_normal(),hit.get_position()/map.map_scale])
	return result

func _route(id: String) -> Dictionary:
	for route in map.map_data.main_route:
		if String(route.id) == id:
			return route
	return {}

func _continuous_story() -> void:
	_release()
	map.queue_free()
	await _settle(2)
	session = preload("res://maps/painted_session.tscn").instantiate()
	session.save_path = "user://campaign_" + str(Time.get_ticks_usec()) + ".json"
	root.add_child(session)
	await _settle(5)
	session._start_new()
	map = session.map
	await _settle(12)
	player = map.player
	_check(map.collision_source_sha256 == validated_hash,"collision source remains frozen for isolated and continuous verification")
	var reset_count: int = map.recoveries
	_check(player.is_on_floor() and player.global_position.distance_to(map.landmark_position("spawn"))<8,"continuous story begins at the actual fresh scene spawn")
	var summit_points: Array = _route("central_to_summit").waypoints
	var east_points: Array = _route("central_to_east").waypoints
	var west_points: Array = _route("central_to_west").waypoints
	var under_points: Array = _route("underworld_return").waypoints
	# Join the eastern route to the real courtyard using its actual central stairs.
	var central_path: Array = []
	for point in summit_points:
		central_path.append(point)
		if map.pixel_to_world(point.pos).distance_to(Vector2(1037,416)*map.map_scale)<8: break
	var east_begins_at_spawn: bool = map.pixel_to_world(east_points[0].pos).distance_to(map.landmark_position("spawn")) < 80
	if not east_begins_at_spawn and not await _follow(central_path,"story_spawn_to_central",reset_count): return
	if not await _follow(east_points,"story_central_to_bow",reset_count): return
	await _interact_now()
	_check(map.has_bow,"continuous story acquires the bow through actual interaction")
	var east_return: Array = _route("bow_to_spawn").get("waypoints",[])
	var explicit_east_return := not east_return.is_empty()
	if not explicit_east_return:
		east_return = east_points.duplicate(true)
		east_return.reverse()
	if not await _follow(east_return,"story_bow_return",reset_count): return
	if not explicit_east_return and not east_begins_at_spawn:
		var central_return := central_path.duplicate(true)
		central_return.reverse()
		if not await _follow(central_return,"story_east_to_spawn",reset_count): return
	if not await _follow(west_points,"story_spawn_to_forge",reset_count): return
	await _interact_now()
	if not await WEST_FORGE_INPUT.play(map, _settle, _interact_now, _check): return
	_check(map.has_axe,"continuous story acquires the axe through the forge chapter")
	var west_return: Array = _route("forge_to_spawn").get("waypoints",[])
	if west_return.is_empty():
		west_return = west_points.duplicate(true)
		west_return.reverse()
	if not await _follow(west_return,"story_forge_return",reset_count): return
	_check(player.is_on_floor() and player.global_position.distance_to(map.landmark_position("spawn")) < 30
		and map.has_axe and map.recoveries == reset_count, "returns from west forge to the foothill on foot with the axe and no recovery")
	var portal_path: Array = _route("spawn_to_portal").get("waypoints",[])
	if portal_path.is_empty():
		portal_path = [{"pos":[950,517],"surface_id":"central_lower_main","action":"walk"},{"pos":map.map_data.landmarks.upper_portal.pos,"surface_id":map.map_data.landmarks.upper_portal.surface_id,"action":"walk"}]
	if not await _follow(portal_path,"story_spawn_to_A",reset_count): return
	var transfer_count: int = map.portal_transfers
	await _interact_now()
	await _settle(55)
	_check(map.active_region == "underworld" and player.is_on_floor() and map.portal_transfers == transfer_count+1,"continuous story enters B only through the A/B portal")
	if not await _follow(under_points,"story_B_soul_B",reset_count): return
	_check(map.has_soul,"continuous story interacts with the actual soul platform")
	await _interact_now()
	await _settle(55)
	_check(map.active_region == "mountain" and player.is_on_floor() and map.portal_transfers == transfer_count+2,"continuous story returns to A only through the B/A portal")
	var portal_return: Array = _route("portal_to_spawn").get("waypoints",[])
	if portal_return.is_empty():
		portal_return = portal_path.duplicate(true)
		portal_return.reverse()
	if not await _follow(portal_return,"story_A_to_lower_court",reset_count): return
	if not await _follow(summit_points,"story_court_to_summit",reset_count): return
	if not await _play_summit(): return
	_check(map.won and map.recoveries == reset_count,"continuous complete story reaches bow, forge, soul and summit without any reset or direct intermediate position assignment")

	_check(session._ending.visible and session.map.session_paused, "real continuous playthrough opens the session ending")
	_check(session.SAVE.read_save(session.save_path).data.progress.won, "real continuous completion is persisted")
	session._ending.hide()
	await _settle(3)
	_check(not player.controls_frozen, "ending closes into playable exploration")
	session._toggle_menu()
	session._save_and_title()
	await _settle(3)
	session._continue_game()
	await _settle(6)
	_check(map.won and map.has_bow and map.has_axe and map.has_soul, "continue retains completed campaign")
	session._save_and_title()
	session._confirm_new()
	await _settle(2)
	_check(session._dialog.visible, "restart asks for confirmation")
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await _settle(10)
	_check(not map.won and not map.has_bow and not map.has_axe and not map.has_soul, "confirmed restart clears only this isolated campaign")
	_check(player.is_on_floor() and player.global_position.distance_to(map.landmark_position("spawn")) < 10 and not player.controls_frozen, "restart returns to a playable grounded spawn")

func _play_summit() -> bool:
	return await SummitInput.play(map, _settle, _check, session._ending)

class SummitInput:
	static func tap(action: StringName, settle: Callable) -> bool:
		if not InputMap.has_action(action) or Input.is_action_pressed(action):
			return false
		for binding in InputMap.action_get_events(action):
			if not (binding is InputEventKey or binding is InputEventMouseButton or binding is InputEventJoypadButton):
				continue
			var event: InputEvent = binding.duplicate() as InputEvent
			event.set("pressed", true)
			Input.parse_input_event(event)
			Input.flush_buffered_events()
			var pressed: bool = Input.is_action_pressed(action)
			await settle.call(1)
			event.set("pressed", false)
			Input.parse_input_event(event)
			Input.flush_buffered_events()
			return pressed and not Input.is_action_pressed(action)
		return false

	static func play(world: Node2D, settle: Callable, check: Callable, ending: Window = null) -> bool:
		await settle.call(4)
		var hero: CharacterBody2D = world.player
		var axe: Node2D = hero.weapons_v2
		var ready: bool = (world.active_region == "mountain" and world.nearby_landmark() == "summit"
			and hero.is_on_floor() and is_zero_approx(hero.velocity.x) and not hero.controls_frozen and hero.can_axe
			and world.has_bow and world.has_axe and world.has_soul
			and not world.won and not world.central_split.opened and (ending == null or not ending.visible))
		check.call(ready, "grounded at the sealed summit with bow, axe and soul before input")
		if not ready:
			return false
		var standing_at: Vector2 = hero.global_position
		var swings: int = axe.attack_count
		var interacted: bool = await tap(&"interact", settle)
		await settle.call(3)
		check.call(interacted and world.message.visible and world.message.text.contains(world.controls.prompt("axe_attack")),
			"summit interact explains how to strike with the current axe_attack binding")
		var still_sealed: bool = (interacted and axe.attack_count == swings
			and hero.is_on_floor() and not hero.controls_frozen and hero.global_position.distance_to(standing_at) < 1.0
			and not world.won and not world.central_split.opened and (ending == null or not ending.visible))
		check.call(still_sealed, "interact at the same grounded summit position neither swings the axe nor opens the mountain or ending")
		if not still_sealed:
			return false
		return await strike(world, settle, check, ending)

	static func strike(world: Node2D, settle: Callable, check: Callable, ending: Window = null) -> bool:
		var axe: Node2D = world.player.weapons_v2
		var swings: int = axe.attack_count
		var deadline: int = Engine.get_physics_frames() + 180
		var pressed: bool = await tap(&"axe_attack", settle)
		var saw_active: bool = false
		while Engine.get_physics_frames() < deadline:
			if axe.selected == "axe" and axe.phase == "active":
				saw_active = true
			if world.won and world.central_split.opened and (ending == null or ending.visible):
				break
			await settle.call(1)
		var swung: bool = pressed and saw_active and axe.attack_count == swings + 1
		check.call(swung, "a fresh bound axe_attack press performs one real axe swing through its active phase")
		var opened: bool = (Engine.get_physics_frames() <= deadline and world.won and world.central_split.opened
			and (ending == null or ending.visible))
		check.call(opened, "summit strike opens the central split and completes the rescue within 180 physics frames")
		return swung and opened

	static func revisit(world: Node2D, settle: Callable, check: Callable) -> void:
		var axe: Node2D = world.player.weapons_v2
		var interacted: bool = await tap(&"interact", settle)
		for frame in 90:
			await settle.call(1)
			if axe.cooldown <= 0.0 and axe.phase == "idle":
				break
		var swings: int = axe.attack_count
		var pressed: bool = await tap(&"axe_attack", settle)
		for frame in 90:
			await settle.call(1)
			if axe.phase == "idle":
				break
		check.call(interacted and pressed and axe.attack_count == swings + 1 and world.won and world.central_split.opened,
			"interact and another real axe swing leave the rescued summit open")

func _follow(waypoints: Array, tag: String, reset_count: int) -> bool:
	for index in waypoints.size():
		var point: Dictionary = waypoints[index]
		var target: Vector2 = map.pixel_to_world(point.pos)
		var action := String(point.get("action","walk"))
		if target.y < player.global_position.y-80 and action != "interact":
			action = "wall_jump" if action == "setup" else action
		if not await _navigate(target,action,String(point.get("surface_id","")),tag+":"+str(index),reset_count,point):
			return false
		if player.global_position.distance_to(map.landmark_position("soul"))<155:
			await _interact_now()
	return true

func _interact_now() -> void:
	_release()
	await _settle(2)
	Input.action_press("interact")
	await _settle(2)
	Input.action_release("interact")
	await _settle(2)
func _release() -> void:
	for action in ["move_left","move_right","move_down","jump","interact","move_up"]:
		Input.action_release(action)

func _settle(frames: int) -> void:
	for frame in frames:
		await physics_frame
		await process_frame

func _check(ok: bool, text_value: String) -> void:
	if ok:
		print("PASS: "+text_value)
	else:
		failures += 1
		printerr("FAIL: "+text_value)
	report_lines.append(("PASS: " if ok else "FAIL: ")+text_value)

func _finish() -> void:
	var report := FileAccess.open("res://generatedpreviews/painted-map/campaign-report.txt",FileAccess.WRITE)
	if report != null:
		report.store_string("\n".join(report_lines))
	if not OS.get_cmdline_user_args().is_empty():
		var suffix := String(OS.get_cmdline_user_args()[0]).validate_filename()
		var named_report := FileAccess.open("res://generatedpreviews/painted-map/campaign-"+suffix+".txt",FileAccess.WRITE)
		if named_report != null: named_report.store_string("\n".join(report_lines))
	print("Painted traversal failures: %d" % failures)
	if is_instance_valid(session):
		await session.prepare_exit()
	quit(0 if failures == 0 else 1)















