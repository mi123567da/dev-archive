extends SceneTree
const ROOM := preload("res://combat/encounters_v2/encounter.tscn")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var room = ROOM.instantiate()
	room.auto_save = false
	root.add_child(room)
	await _frames(5)
	room.retry()
	await _frames(5)
	var enemy = room.enemies[0]
	enemy.position = room.player.position + Vector2(110, 0)
	enemy.home = enemy.position
	enemy.move_speed = 0
	enemy.health = 10
	var shot := {"bullet": null, "tail_gap": INF, "flight_time": -1.0}
	room.player.bullet_fired.connect(_record_launch.bind(room.player.bow_presentation, shot), CONNECT_ONE_SHOT)
	await _frames(3)
	Input.action_press("shoot")
	await _frames(1)
	Input.action_release("shoot")
	_check(is_instance_valid(shot.bullet) and shot.bullet._w02_available, "actual shot uses the imported arrow frames")
	_check(shot.flight_time == 0.0 and shot.tail_gap < 0.01,
		"first arrow tail meets the release nock (time=%.3f s, gap=%.6f world units)" % [shot.flight_time, shot.tail_gap])
	await _frames(9)
	_check(enemy.health == 9, "actual arrow still applies one hit")
	var impacts := get_nodes_in_group("w02_arrow_impact")
	_check(impacts.size() == 1, "real collision creates one independent impact animation")
	if not impacts.is_empty():
		var impact = impacts[0]
		room.set_paused(true)
		var before: float = impact._time
		await _frames(10)
		_check(is_equal_approx(impact._time, before), "pause freezes the impact animation")
		room.set_paused(false)
		room._clear_arrows()
		await _frames(2)
		_check(get_nodes_in_group("w02_arrow_impact").is_empty(), "room cleanup removes residual impact animations")
	room.queue_free()
	await _frames(3)
	print("ARROW_VISUAL failures=%d" % failures)
	quit(1 if failures else 0)

func _record_launch(bullet: Node2D, bow: Node2D, shot: Dictionary) -> void:
	shot.bullet = bullet
	if not bullet._w02_available or bow.current_action() != "bow_release":
		return
	var flight: Node2D = bullet._w02_arrow
	var tail: Array = flight._selected_frame.shaft_tail_socket_px
	var nock: Array = bow._selected_frame.string_nock_px
	var origin: Array = bow._selected_frame.origin_px
	var tail_world: Vector2 = flight._sprite.to_global(Vector2(float(tail[0]), float(tail[1])))
	var nock_world := bow.to_global(Vector2(float(nock[0]) - float(origin[0]), float(nock[1]) - float(origin[1])))
	shot.tail_gap = tail_world.distance_to(nock_world)
	shot.flight_time = flight._time

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, message: String) -> void:
	if ok: print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
