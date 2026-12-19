extends SceneTree

var failures := 0
var shots := 0

func _initialize() -> void:
	_run.call_deferred()

func frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

const KEYS := {"move_right": KEY_D, "move_left": KEY_A, "move_down": KEY_S, "jump": KEY_SPACE, "shoot": KEY_J, "axe_attack": KEY_V}

func key(action: String, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEYS[action]
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func hold(action: String, count: int) -> void:
	key(action, true)
	await frames(count)
	key(action, false)
	await frames(2)

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func _run() -> void:
	var scene := preload("res://maps/painted_session.tscn")
	var session = scene.instantiate()
	var path := "user://forge-path-%d.json" % OS.get_process_id()
	session.save_path = path
	root.add_child(session)
	await frames(5)
	session._start_new()
	var map = session.map
	var p = map.player
	var gate = map.forge_path
	var data := {"progress":{"has_bow":true,"has_axe":false,"has_soul":false,"won":false}, "checkpoints":{"mountain":"forge","underworld":"underworld_portal"}, "active_region":"mountain", "world_state":{}}
	map.apply_campaign(data)
	await frames(20)
	await hold("move_right",120)
	var near: Vector2 = p.position
	check(near.distance_to(gate.stone.position) < 105 and near.x < gate.stone.position.x and p.is_on_floor(), "forge approach physically stops at stone")
	await hold("axe_attack",40)
	check(gate.stone.visible and p.weapons_v2.attack_count == 0, "no axe: stone stays closed")
	key("move_down", true)
	await hold("jump",3)
	key("move_down", false)
	await frames(30)
	await hold("move_right",110)
	check(p.position.x > gate.stone.position.x + 100 and p.position.y > near.y and p.is_on_floor(), "closed stone: lower old road walkable")
	data.progress.has_axe = true
	map.apply_campaign(data)
	await frames(20)
	check(map.hint.text.contains("斧纹试石") and map.hint.text.contains(map.controls.prompt("axe_attack")) and not gate.overview_path.visible, "legacy forge arrival shows bound attack hint and closed route")
	await hold("move_right",120)
	check(gate.stone.visible and p.can_axe, "old save with axe still has optional trial")
	p.bullet_fired.connect(func(_bullet): shots += 1)
	await hold("move_left",3)
	await hold("shoot",2)
	await frames(40)
	check(shots == 1 and gate.stone.visible, "arrow fired away from stone")
	var swings: int = p.weapons_v2.attack_count
	await hold("axe_attack",2)
	await frames(65)
	check(p.weapons_v2.attack_count == swings + 1 and gate.stone.visible, "real backward axe swing misses")
	await hold("move_right",12)
	await hold("axe_attack",2)
	await frames(50)
	check(p.weapons_v2.attack_count == swings + 2 and not gate.stone.visible and gate.stone.collision_layer == 0, "first forward axe impact clears collider")
	var road_frames := 0
	var recoveries: int = map.recoveries
	key("move_right", true)
	for i in 450:
		await frames(1)
		if map.standing_body() == gate.beyond:
			road_frames += 1
		if p.position.x > 340 * map.map_scale:
			break
	key("move_right", false)
	await frames(15)
	print("far bank: ", p.position / map.map_scale, " floor=", map.standing_body(), " road_frames=", road_frames, " recoveries=", map.recoveries - recoveries)
	check(road_frames > 40 and p.position.x > 340 * map.map_scale and absf(p.position.y/map.map_scale-285) < 8 and p.is_on_floor() and map.standing_body() == map.bodies["repair_flight_062"] and recoveries == map.recoveries, "walk from near bank over shortcut onto existing far terrain")
	var saved := preload("res://maps/painted_save.gd").read_save(path)
	check(saved.ok and saved.data.world_state.get(gate.STATE_KEY,false), "campaign autosave contains broken stone")
	session.queue_free()
	await frames(6)
	session = scene.instantiate()
	session.save_path = path
	root.add_child(session)
	await frames(5)
	if saved.ok:
		session.map.apply_campaign(saved.data)
		check(not session.map.forge_path.stone.visible and session.map.forge_path.beyond.collision_layer == 1 and session.map.forge_path.overview_path.visible, "fresh scene restores open path")
	session.queue_free()
	await frames(6)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	quit(1 if failures else 0)
