extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const ROUTES := preload("res://map_data.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var level := MAIN_SCENE.instantiate()
	root.add_child(level)
	for _frame in 4:
		await physics_frame
	level._on_interact()
	var routes: Dictionary = {}
	for route in level.main_route_platforms:
		routes[String(route.id)] = route
	var lower: Array = routes["east_lower"].anchors
	var middle: Array = routes["east_middle"].anchors
	var upper: Array = routes["east_upper"].anchors
	if not await _walk_route(level, lower, false, "east lower ascent"):
		quit(1)
		return
	if not await _walk_route(level, middle.slice(1), false, "east middle ascent", true):
		quit(1)
		return
	if not await _walk_route(level, upper.slice(1), false, "east upper ascent", true):
		quit(1)
		return
	level._on_interact()
	if not level.has_bow:
		printerr("FAIL: bow interaction at the east peak")
		quit(1)
		return
	print("PASS: walked from the foot to the east peak and acquired the bow")

	# Descend through east_upper at x≈9800; the independent east_middle body
	# should catch the player after the temporary collision exception clears.
	if not await _walk_to(level, Vector2(9800, -900), "move_left", "east drop point"):
		quit(1)
		return
	if not await _drop_to(level, "east_middle"):
		printerr("FAIL: down+jump from east_upper did not land on east_middle; pos=%s floor=%s" % [level.player.global_position, level.player.is_on_floor()])
		quit(1)
		return
	print("PASS: down+jump drops from east_upper onto east_middle at %s" % level.player.global_position)

	if not await _walk_to(level, Vector2(10000, -570), "move_right", "east middle lower landing"):
		quit(1)
		return
	if not await _drop_to(level, "east_lower"):
		quit(1)
		return
	print("PASS: down+jump drops from east_middle onto east_lower at %s" % level.player.global_position)
	if not await _walk_route(level, lower, true, "east lower return"):
		quit(1)
		return
	if not await _walk_to(level, ROUTES.SPAWN, "move_left", "foot base return"):
		quit(1)
		return
	var back_at_foot := absf(level.player.global_position.x - ROUTES.SPAWN.x) < 90.0 and absf(level.player.global_position.y - ROUTES.SPAWN.y) < 90.0
	print("EAST_CURVED_ROUTE=PASS back_at_foot=%s pos=%s" % [back_at_foot, level.player.global_position])
	quit(0 if back_at_foot else 1)

func _drop_to(level: Node, expected_route: String) -> bool:
	Input.action_press("move_down")
	Input.action_press("jump")
	for _frame in 2:
		await physics_frame
	Input.action_release("jump")
	Input.action_release("move_down")
	for _frame in 180:
		await physics_frame
		if level.player.is_on_floor() and _standing_on(level.player, expected_route):
			return true
	return false

func _walk_route(level: Node, points: Array, reverse: bool, tag: String, jump_first := false) -> bool:
	var ordered := points.duplicate()
	if reverse:
		ordered.reverse()
	for point in ordered:
		var target: Vector2 = point
		var direction := "move_right" if target.x >= level.player.global_position.x else "move_left"
		if absf(target.x - level.player.global_position.x) < 20.0:
			continue
		if not await _walk_to(level, target, direction, tag, jump_first):
			return false
		jump_first = false
	return true

func _walk_to(level: Node, target: Vector2, direction: String, tag: String, jump := false) -> bool:
	Input.action_press(direction)
	if jump:
		Input.action_press("jump")
	var reached := false
	for _frame in 1500:
		await physics_frame
		if jump:
			Input.action_release("jump")
			jump = false
		if absf(level.player.global_position.x - target.x) <= 32.0 and absf(level.player.global_position.y - target.y) <= 90.0:
			reached = true
			break
		if level.player.global_position.y > 850.0:
			break
	Input.action_release(direction)
	await physics_frame
	print("%s reached=%s pos=%s floor=%s" % [tag, reached, level.player.global_position, level.player.is_on_floor()])
	return reached and level.player.is_on_floor()

func _standing_on(player: CharacterBody2D, route_id: String) -> bool:
	for index in player.get_slide_collision_count():
		var collision := player.get_slide_collision(index)
		if collision.get_collider() is StaticBody2D and String(collision.get_collider().get_meta("platform_id", "")) == route_id:
			return true
	return false
