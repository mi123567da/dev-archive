extends SceneTree
const SCENE := preload("res://maps/painted_map.tscn")
const PLAN_PATH := "res://generatedpreviews/painted-route/route-plan.json"
const OUTPUT := "res://generatedpreviews/painted-route"
var map: Node2D
var player: CharacterBody2D
var lines: PackedStringArray = []
var failures := 0
var route_id := "central_to_east"
var max_stage := 1000

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty(): route_id = args[0]
	if args.size() > 1: max_stage = args[1].to_int()
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLAN_PATH))
	var route: Dictionary = {}
	for entry in plan.main_route + plan.branch_paths:
		if String(entry.id) == route_id:
			route = entry
			break
	if route.is_empty():
		_note("FAIL missing route " + route_id)
		quit(1)
		return
	map = SCENE.instantiate()
	root.add_child(map)
	await _step(12)
	player = map.player
	_note("SOURCE_JSON_SHA256=" + map.collision_source_sha256)
	_note("PLAN_JSON_SHA256=" + String(plan.source_sha256))
	var waypoints: Array = route.waypoints
	_release()
	# One isolated entrance placement. Every subsequent position is physics-driven.
	player.global_position = map.pixel_to_world(waypoints[0].pos) - Vector2(0,2)
	player.reset_air_jumps()
	map.active_region = String(route.region)
	await _step(8)
	_note("START route=%s feet=%s support=%s floor=%s" % [route_id,player.global_position / map.map_scale,_support(),player.is_on_floor()])
	if not player.is_on_floor(): failures += 1
	var recoveries_before: int = map.recoveries
	for index in range(1,mini(waypoints.size(),max_stage + 1)):
		if not await _navigate(waypoints[index],index,recoveries_before):
			failures += 1
			break
	_release()
	_note("END route=%s failures=%d recoveries=%d feet=%s floor=%s support=%s" % [route_id,failures,map.recoveries-recoveries_before,player.global_position / map.map_scale,player.is_on_floor(),_support()])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var report := FileAccess.open(OUTPUT + "/" + route_id + "-probe.txt",FileAccess.WRITE)
	report.store_string("\n".join(lines))
	quit(0 if failures == 0 else 1)

func _navigate(waypoint: Dictionary, index: int, recoveries_before: int) -> bool:
	var target: Vector2 = map.pixel_to_world(waypoint.pos)
	var action := String(waypoint.get("action","walk"))
	var surface := String(waypoint.get("surface_id",""))
	var jump_hold := 0
	var inputs := 0
	var last_jump := -100
	var previous := player.global_position
	var stall := 0
	var ground_distance := 0.0
	var air_distance := 0.0
	var input_plan: Array = waypoint.get("input_plan",[])
	var plan_duration := 0
	for slice in input_plan: plan_duration += int(slice.frames)
	for frame in 700:
		var movement := player.global_position.distance_to(previous)
		if player.is_on_floor(): ground_distance += movement
		else: air_distance += movement
		stall = stall + 1 if movement < 1.0 else 0
		previous = player.global_position
		Input.action_release("move_left")
		Input.action_release("move_right")
		var dx := target.x - player.global_position.x
		var dy := target.y - player.global_position.y
		var direction := 1 if dx > 0 else -1
		if waypoint.has("climb_direction") and dy < -3.0:
			direction = int(waypoint.climb_direction)
		if float(player.get("_wall_cling_time")) > 0.03 and dy < -20.0:
			direction = int(player.get("_wall_direction"))
		if frame < plan_duration:
			var slice_start := 0
			for slice in input_plan:
				if frame < slice_start + int(slice.frames):
					direction = int(slice.get("move",0))
					if direction != 0: Input.action_press("move_right" if direction > 0 else "move_left")
					Input.action_release("jump")
					if frame == slice_start and bool(slice.get("jump",false)):
						Input.action_press("jump")
						inputs += 1
						_note("PLAN_INPUT stage=%d frame=%d jump feet=%s used=%s" % [index,frame,player.global_position/map.map_scale,player.jumps_used])
					break
				slice_start += int(slice.frames)
			await _step(1)
			continue
		if frame >= int(waypoint.get("horizontal_delay_frames",0)) and (absf(dx) > 8.0 or dy < -25.0):
			Input.action_press("move_right" if direction > 0 else "move_left")
		if player.is_on_floor() and player.global_position.distance_to(target) < 24.0 and _support() == surface:
			_release()
			_note("PASS stage=%d target=%s feet=%s support=%s action=%s jumps=%d ground=%.1f air=%.1f frames=%d" % [index,waypoint.pos,player.global_position/map.map_scale,_support(),action,inputs,ground_distance,air_distance,frame])
			if action in ["interact","portal"]:
				Input.action_press("interact")
				await _step(1)
				Input.action_release("interact")
			return true
		if jump_hold > 0:
			jump_hold -= 1
			if jump_hold <= 2: Input.action_release("jump")
		else: Input.action_release("jump")
		var specified_air_frame := int(waypoint.get("air_jump_frame",-1))
		if jump_hold == 0 and frame - last_jump >= 4:
			var wall_window := float(player.get("_wall_cling_time")) > 0.03 and dy < -15.0
			var launch := action in ["jump","wall_jump"] and frame == 0
			var obstacle := stall >= 24
			var second := not player.is_on_floor() and int(player.jumps_used) < 2 and (
				(frame == specified_air_frame) if specified_air_frame >= 0 else (
				action in ["jump","wall_jump"] and player.velocity.y > -60.0 and (dy < -20.0 or absf(dx)>55.0)))
			if launch or obstacle or second or wall_window:
				Input.action_press("jump")
				jump_hold = 4
				last_jump = frame
				inputs += 1
				stall = 0
				_note("INPUT stage=%d frame=%d fresh_jump=%d feet=%s velocity=%s support=%s wall=%s" % [index,frame,inputs,player.global_position/map.map_scale,player.velocity,_support(),_wall_body()])
		if frame % 120 == 0:
			_note("TRACE stage=%d frame=%d feet=%s velocity=%s floor=%s jumps_used=%s contacts=%s" % [index,frame,player.global_position/map.map_scale,player.velocity,player.is_on_floor(),player.jumps_used,_contacts()])
		await _step(1)
		if map.recoveries != recoveries_before: break
	_release()
	_note("FAIL stage=%d target=%s expected=%s feet=%s velocity=%s floor=%s support=%s action=%s contacts=%s" % [index,waypoint.pos,surface,player.global_position/map.map_scale,player.velocity,player.is_on_floor(),_support(),action,_contacts()])
	return false

func _support() -> String:
	var body: StaticBody2D = map.standing_body()
	return String(body.get_meta("id","")) if body != null else ""

func _wall_body() -> String:
	for index in player.get_slide_collision_count():
		var hit := player.get_slide_collision(index)
		if absf(hit.get_normal().x) >= 0.8:
			return String(hit.get_collider().get_meta("id",""))
	return ""

func _contacts() -> Array:
	var contacts: Array = []
	for index in player.get_slide_collision_count():
		var hit := player.get_slide_collision(index)
		contacts.append([hit.get_collider().name,hit.get_normal(),hit.get_position()/map.map_scale])
	return contacts

func _release() -> void:
	for action in ["move_left","move_right","jump","interact","move_up"]:
		Input.action_release(action)

func _step(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame

func _note(message: String) -> void:
	print(message)
	lines.append(message)
