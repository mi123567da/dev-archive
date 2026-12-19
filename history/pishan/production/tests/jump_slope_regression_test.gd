extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const PLAYER := preload("res://player.gd")
const DOWNHILL_START := Vector2(3500.0, -430.0)
const DOWNHILL_END_X := 5050.0
const FOOT_BASE_X := 5200.0
# Independent expectations for the 60 Hz movement contract.
const DT := 1.0 / 60.0
const COAST := 190.0
const BRAKE := 2200.0
const FOOT_HALF_WIDTH := 15.0
const CONTACT_EPS := 0.25

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# Sample after movement and inject new presses between physics steps.
	Engine.max_physics_steps_per_frame = 1
	for brake in [false, true]:
		if not await _west_route(brake):
			_finish()
			return
	for uphill in [false, true]:
		for brake in [false, true]:
			var right := await _mirror(1, uphill, brake)
			var left := await _mirror(-1, uphill, brake)
			_check(right.distance_to(left) < CONTACT_EPS,
				"mirrored landings agree uphill=%s brake=%s" % [uphill, brake])
	_finish()


func _west_route(brake: bool) -> bool:
	var map := MAIN_SCENE.instantiate() as Node2D
	_check(map != null and map.get_script() != null, "map loads for downhill jump regression")
	if map == null or map.get_script() == null:
		return false
	root.add_child(map)
	await _settle(3)
	var player := map.get("player") as CharacterBody2D
	if player == null or player.get_script() == null:
		_check(false, "player exists for downhill movement")
		map.queue_free()
		return false
	# This fixture isolates slope movement; gate resistance is covered separately.
	var bow_gate: Node = map.get("bow_gate")
	if is_instance_valid(bow_gate):
		bow_gate.queue_free()
		await _settle(2)
	var floors: Array[PackedVector2Array] = []
	for room in map.get("rooms"):
		if room.id.begins_with("room_west_climb_main") or room.id.begins_with("room_foot_base"):
			floors.append(room.floor_points)
	await _downhill(player, floors, brake)
	map.queue_free()
	await _settle(2)
	return true


func _downhill(player: CharacterBody2D, floors: Array[PackedVector2Array], brake: bool) -> void:
	var mode := "brake" if brake else "coast"
	player.global_position = DOWNHILL_START
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	await _settle(5)
	_check(_landed(player), mode + " starts on the west slope's solid floor")
	if not _landed(player):
		return
	var start_position := player.global_position
	var last_jump_frame := -100
	var successful_jumps := 0
	var apex_excursions := 0
	var landings := 0
	var takeoff_y := 0.0
	var route_ok := true
	Input.action_press(&"move_right")
	for frame in 440:
		var before := player.global_position
		var on_floor := player.is_on_floor()
		# The original 55 iterations included one 13-tick takeoff. Sample all 67 ticks.
		if on_floor and frame - last_jump_frame >= 67 and successful_jumps < 4:
			takeoff_y = before.y
			last_jump_frame = frame
			Input.action_press(&"jump")
		await _settle(1)
		if frame == last_jump_frame:
			Input.action_release(&"jump")
			if player.velocity.y < -300.0 and not player.is_on_floor():
				successful_jumps += 1
		if frame == last_jump_frame + 12 and player.global_position.y < takeoff_y - 60.0:
			apex_excursions += 1
		var step := player.global_position.x - before.x
		var valid_until_now := route_ok
		var gap := _floor_y(floors, player.global_position.x) - player.global_position.y
		route_ok = route_ok and step >= -0.01 and step < 12.0
		if player.is_on_floor():
			if not on_floor:
				landings += 1
				route_ok = route_ok and _landed(player)
			# Floor snapping during the following walk can have no new slide collision.
			route_ok = route_ok and absf(gap) < CONTACT_EPS and player.get("jumps_used") == 0
		else:
			route_ok = route_ok and gap > 0.0 and player.get("jumps_used") == 1
		if valid_until_now and not route_ok:
			print("ROUTE %s tick=%d dx=%.4f gap=%.4f floor=%s" % [mode, frame + 1, step, gap, player.is_on_floor()])
		if player.global_position.x >= DOWNHILL_END_X:
			break
	Input.action_release(&"move_right")
	var release := player.global_position
	_check(route_ok and successful_jumps == 4 and apex_excursions == 4 and landings == 3,
		mode + " four separate jumps, three solid landings and continuous forward travel")
	_check(not player.is_on_floor() and release.x >= DOWNHILL_END_X
		and release.x < DOWNHILL_END_X + 8.0 and is_equal_approx(player.velocity.x, 425.0)
		and player.velocity.y >= 0.0 and player.velocity.y < 30.0,
		mode + " releases at the fourth apex with forward momentum")
	if brake:
		Input.action_press(&"move_down")
	# At x=5210 the unbraked player is still airborne. Predict the first
	# crossing of the actual floor independently of the observed landing tick.
	var predicted_x := release.x
	var predicted_y := release.y
	var vx := 425.0
	var vy := player.velocity.y
	var ticks := 0
	var trajectory_ok := true
	var hit := false
	for tick in range(1, 121):
		ticks = tick
		vx = maxf(0.0, vx - (BRAKE if brake else COAST) * DT)
		vy += 1450.0 * DT
		predicted_x += vx * DT
		predicted_y += vy * DT
		var floor_y := _floor_y(floors, predicted_x)
		hit = predicted_y >= floor_y
		await _settle(1)
		trajectory_ok = trajectory_ok and absf(player.global_position.x - predicted_x) < 0.1 \
			and absf(player.velocity.x - vx) < 0.05 and player.is_on_floor() == hit
		if hit or player.is_on_floor():
			trajectory_ok = trajectory_ok and absf(player.global_position.y - floor_y) < CONTACT_EPS
			break
		trajectory_ok = trajectory_ok and absf(player.global_position.y - predicted_y) < 0.1 \
			and player.get_slide_collision_count() == 0 and player.get("jumps_used") == 1
	Input.action_release(&"move_down")
	var landing := player.global_position
	print("DOWNHILL_RESULT start=%s final=%s jumps=%d apexes=%d floor=%s" % [start_position, landing, successful_jumps, apex_excursions, player.is_on_floor()])
	print("PATH %s release=%s ticks=%d dx=%.6f predicted_x=%.6f" % [mode, release, ticks, landing.x - release.x, predicted_x])
	_check(trajectory_ok and hit, mode + " follows the predicted flight to the first terrain contact")
	_check(landing.x > start_position.x + 1100.0 and landing.x > release.x
		and (landing.x < FOOT_BASE_X if brake else landing.x > FOOT_BASE_X),
		mode + " lands on the west slope when braking and on the adjoining foot otherwise")
	_check(landing.y > start_position.y + 180.0 and _landed(player),
		mode + " downhill travel settles on lower solid terrain and resets the jump")
	await _check_rest(player, mode)


# The player's origin is at the centre of the bottom of a 30 px rectangle.
# Clip each floor segment to the footprint and take its highest endpoint.
func _floor_y(floors: Array[PackedVector2Array], x: float) -> float:
	var height := INF
	for points in floors:
		for i in range(1, points.size()):
			var a := points[i - 1]
			var b := points[i]
			var left := maxf(x - FOOT_HALF_WIDTH, minf(a.x, b.x))
			var right := minf(x + FOOT_HALF_WIDTH, maxf(a.x, b.x))
			if left <= right and a.x != b.x:
				var u := left if (b.y - a.y) / (b.x - a.x) > 0.0 else right
				height = minf(height, remap(u, a.x, b.x, a.y, b.y))
	return height


func _mirror(side: int, uphill: bool, brake: bool) -> Vector2:
	var label := "side=%d uphill=%s brake=%s" % [side, uphill, brake]
	var world := Node2D.new()
	root.add_child(world)
	var body := StaticBody2D.new()
	body.add_to_group("solid_terrain")
	world.add_child(body)
	var shape := CollisionPolygon2D.new()
	var end := Vector2(300, -270) if uphill else Vector2(800, 240)
	shape.polygon = PackedVector2Array([Vector2(-800, 0), Vector2.ZERO, end,
		Vector2(900, end.y), Vector2(900, 400), Vector2(-800, 400)])
	shape.scale.x = side
	body.add_child(shape)
	var player := PLAYER.new()
	player.position = Vector2(-65 * side, -1)
	world.add_child(player)
	await _settle(15)
	_check(_landed(player), label + " starts on solid ground")
	# A running jump reaches the steep uphill face while still rising.
	var key := &"move_right" if side > 0 else &"move_left"
	Input.action_press(key)
	await _settle(4)
	Input.action_release(key)
	await _settle(3)
	Input.action_press(key)
	Input.action_press(&"jump")
	var rising := 0
	var speed := 520.0
	var flight_ok := true
	var ticks := 0
	for tick in range(1, 91):
		if tick == 4:
			Input.action_release(&"jump")
			Input.action_release(key)
		if brake and tick == 19:
			Input.action_press(&"move_down")
		if tick * DT > 0.16:
			speed = maxf(0.0, speed - (BRAKE if brake and tick >= 19 else COAST) * DT)
		var before := player.position.x
		await _settle(1)
		ticks = tick
		var dx := (player.position.x - before) * side
		flight_ok = flight_ok and dx >= -0.01 and dx < 12.0 and not player.is_on_wall()
		if player.is_on_floor() and player.velocity.y < 0.0:
			rising += 1
			flight_ok = flight_ok and not player._is_grounded()
		if player._is_grounded():
			break
		flight_ok = flight_ok and player.jumps_used == 1 and absf(player._flight_speed * side - speed) < 0.05
	Input.action_release(&"jump")
	Input.action_release(key)
	Input.action_release(&"move_down")
	var landing := Vector2(player.position.x * side, player.position.y)
	var floor_y := (landing.x + FOOT_HALF_WIDTH) * -0.9 if uphill else (landing.x - FOOT_HALF_WIDTH) * 0.3
	print("SLOPE %s rising=%d tick=%d landing=%s" % [label, rising, ticks, player.position])
	_check(flight_ok and (rising > 0) == uphill, label + " keeps directed flight through rising contact")
	_check(_landed(player) and landing.x > FOOT_HALF_WIDTH and absf(landing.y - floor_y) < CONTACT_EPS,
		label + " lands on the intended incline")
	await _check_rest(player, label)
	world.queue_free()
	await _settle(2)
	return landing


func _landed(player: CharacterBody2D) -> bool:
	if not player.is_on_floor() or not player.call("_is_grounded") or player.get("jumps_used") != 0 \
			or not is_zero_approx(player.get("_flight_speed")) or not is_zero_approx(player.velocity.y):
		return false
	for index in player.get_slide_collision_count():
		var contact := player.get_slide_collision(index)
		var collider := contact.get_collider()
		if collider is Node and collider.is_in_group("solid_terrain") \
				and contact.get_normal().dot(Vector2.UP) >= cos(player.floor_max_angle):
			return true
	return false


func _check_rest(player: CharacterBody2D, label: String) -> void:
	var landing := player.global_position
	var stable := true
	for tick in 30:
		await _settle(1)
		stable = stable and _landed(player) and player.velocity.is_zero_approx() \
			and player.global_position.distance_to(landing) < CONTACT_EPS
	_check(stable, label + " stays grounded and still for 30 ticks")


func _settle(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)


func _finish() -> void:
	if failures == 0:
		print("PASS: repeated downhill jumps on solid mountain terrain")
		quit(0)
	else:
		printerr("FAIL: %d downhill jump check(s) failed" % failures)
		quit(1)
