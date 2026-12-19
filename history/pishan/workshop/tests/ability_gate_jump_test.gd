extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var map := MAIN_SCENE.instantiate()
	if map == null or map.get_script() == null:
		printerr("FAIL: main scene script failed to instantiate")
		quit(1)
		return
	root.add_child(map)
	await _step(3)
	var player: CharacterBody2D = map.get("player")
	if player == null or player.get_script() == null:
		printerr("FAIL: player script failed to instantiate")
		map.queue_free()
		quit(1)
		return
	var routes: Array = map.get("main_route_platforms")
	var west := _route_by_id(routes, "west_climb_main")
	var central := _route_by_id(routes, "central_climb_main")
	if west.is_empty() or central.is_empty():
		_check(false, "gate test routes exist")
		quit(1)
		return
	_check(not map.get("has_bow") and not map.get("has_axe"), "player begins without either gate ability")
	await _try_gate(map, player, west, 4700.0, "bow_gate", -1.0, 4400.0)
	await _try_gate(map, player, central, 4730.0, "axe_gate", 1.0, 5200.0)
	map.queue_free()
	await _step(2)
	if failures == 0:
		print("PASS: bow and axe gates resist real double-jump bypass attempts")
		quit(0)
	else:
		printerr("FAIL: %d ability gate check(s) failed" % failures)
		quit(1)


func _try_gate(map: Node, player: CharacterBody2D, route: Dictionary, start_x: float,
		gate_id: String, direction: float, gate_x: float) -> void:
	var gate: StaticBody2D = map.get(gate_id)
	_check(gate != null and is_instance_valid(gate), "%s exists before ability unlock" % gate_id)
	var surface := _surface_y_at_x(route, start_x)
	_check(is_finite(surface), "%s approach point lies on its real route" % gate_id)
	if not is_finite(surface):
		return
	player.global_position = Vector2(start_x, surface - 2.0)
	player.velocity = Vector2.ZERO
	player.reset_air_jumps()
	await _step(4)
	_check(player.is_on_floor(), "%s attempt begins grounded on the route (pos=%s expected_y=%.1f)" % [gate_id, player.global_position, surface])
	if not player.is_on_floor():
		return
	var original_has_bow: bool = map.get("has_bow")
	var original_has_axe: bool = map.get("has_axe")
	Input.action_press(&"move_right" if direction > 0.0 else &"move_left")
	Input.action_press(&"jump")
	await _step(2)
	Input.action_release(&"jump")
	await _step(16)
	Input.action_press(&"jump")
	await _step(2)
	Input.action_release(&"jump")
	await _step(150)
	Input.action_release(&"move_right" if direction > 0.0 else &"move_left")
	var ended_on_approach_side := (player.global_position.x - gate_x) * direction < -20.0
	_check(ended_on_approach_side and is_instance_valid(gate)
		and bool(map.get("has_bow")) == original_has_bow and bool(map.get("has_axe")) == original_has_axe,
		"%s blocks the real two-jump attempt from x=%.0f; ended at %s" % [gate_id, start_x, player.global_position])
	await _step(2)


func _surface_y_at_x(route: Dictionary, x: float) -> float:
	var points: PackedVector2Array = route.get("points", PackedVector2Array())
	for index in range(points.size() - 1):
		var a: Vector2 = points[index]
		var b: Vector2 = points[index + 1]
		if x >= minf(a.x, b.x) and x <= maxf(a.x, b.x):
			if is_equal_approx(a.x, b.x):
				return minf(a.y, b.y)
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return INF


func _route_by_id(routes: Array, route_id: String) -> Dictionary:
	for route in routes:
		if String(route.get("id", "")) == route_id:
			return route
	return {}


func _step(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
