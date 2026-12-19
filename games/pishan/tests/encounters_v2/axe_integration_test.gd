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
	enemy.position = room.player.position + Vector2(65, 0)
	enemy.patrol_radius = 0
	enemy.home = enemy.position
	enemy.move_speed = 0
	enemy.health = 10
	await _frames(2)
	Input.action_press("axe_attack")
	await _frames(30)
	Input.action_release("axe_attack")
	await _frames(2)
	_check(enemy.health == 10 and room.player.weapons_v2.attack_count == 0, "axe cannot attack before it is acquired")
	room.player.can_axe = true
	await _frames(2)
	var result := {"damage": 0, "count": 0}
	room.player.axe_landed.connect(func(_target: Node2D, damage: int):
		result.damage = damage
		result.count += 1)
	Input.action_press("axe_attack")
	await _frames(10)
	Input.action_release("axe_attack")
	_check(enemy.health == 10, "axe windup does not damage early")
	await _frames(27)
	print("AXE_DIAG health=", enemy.health, " events=", result, " attacks=", room.player.weapons_v2.attack_count, " phase=", room.player.weapons_v2.phase, " p=", room.player.global_position, " enemy=", enemy.global_position)
	_check(enemy.health == 7 and result.count == 1 and result.damage == 3, "real axe input lands one three-point hit")
	await _frames(30)
	_check(enemy.health == 7, "one swing cannot repeatedly hit the same enemy")
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(12, 100)
	shape.shape = rect
	wall.position = room.player.position + Vector2(30, -35)
	wall.add_child(shape)
	room.battlefield.add_child(wall)
	await _frames(3)
	Input.action_press("axe_attack")
	await _frames(1)
	Input.action_release("axe_attack")
	await _frames(35)
	_check(enemy.health == 7, "solid wall blocks a subsequent axe hit")
	room.queue_free()
	await _frames(3)
	print("AXE_INTEGRATION failures=%d" % failures)
	quit(1 if failures else 0)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, message: String) -> void:
	if ok: print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
