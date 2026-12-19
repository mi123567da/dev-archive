extends StaticBody2D
## Flat-ground optional encounter actor. Existing arrows call the zero-argument hit().

signal destroyed(enemy: Node2D)
signal attack_requested(kind: String, origin: Vector2, target: Vector2)
signal warning_started(kind: String)

const MELEE_REACH := 100.0
const STEALTH_RANGE_SCALE := 0.4

@export_enum("melee", "ranged", "guardian") var kind := "melee"
@export var max_health := 3
@export var patrol_radius := 65.0
@export var leash_radius := 280.0
@export var detection_range := 500.0
@export var move_speed := 95.0
var health := 3
var state := "patrol"
var state_time := 0.0
var home := Vector2.ZERO
var target_player: CharacterBody2D
var locked_target := Vector2.ZERO
var locked_origin := Vector2.ZERO
var attack_kind := ""
var attacks_fired := 0
var warning_duration := 0.85
var attack_enabled := true
var _patrol_direction := -1.0
var _next_slam := false
var _hurt_time := 0.0

func _ready() -> void:
	home = position
	health = max_health
	collision_layer = 2
	collision_mask = 0
	var shape_node := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(46, 74 if kind == "guardian" else 62)
	shape_node.shape = shape
	shape_node.position.y = -32
	add_child(shape_node)
	add_to_group("encounters_v2_enemy")
	queue_redraw()

func _physics_process(delta: float) -> void:
	_hurt_time = maxf(0.0, _hurt_time - delta)
	if not attack_enabled or health <= 0 or not is_instance_valid(target_player):
		queue_redraw()
		return
	state_time += delta
	var distance := absf(target_player.position.x - position.x)
	var within_leash := absf(target_player.position.x - home.x) <= leash_radius
	if state == "windup":
		# Leaving the pursuit boundary cancels even a pending attack.
		if not within_leash:
			_enter("return")
		elif state_time >= warning_duration:
			attacks_fired += 1
			attack_requested.emit(attack_kind, locked_origin, locked_target)
			# A lethal hit can stop this actor synchronously from the signal handler.
			if attack_enabled and state == "windup":
				_enter("recover")
	elif state == "recover":
		if state_time >= (1.25 if kind == "guardian" else 1.0):
			_enter("patrol")
	elif state == "return":
		position.x = move_toward(position.x, home.x, move_speed * delta)
		if absf(position.x - home.x) < 1.0:
			_enter("patrol")
	elif not within_leash:
		if absf(position.x-home.x) > patrol_radius + 1.0:
			_enter("return")
		else:
			_patrol(delta)
	elif distance <= _alert_range():
		if kind == "melee" and distance > MELEE_REACH:
			_enter_if_changed("chase")
			position.x = clampf(move_toward(position.x, target_player.position.x, move_speed * delta), home.x - leash_radius, home.x + leash_radius)
		else:
			_begin_warning()
	else:
		_patrol(delta)
	queue_redraw()

func _alert_range() -> float:
	if state != "patrol":
		return detection_range
	if target_player.get(&"awaiting_spawn_contact") == true:
		return minf(detection_range, MELEE_REACH)
	if target_player.has_method(&"is_stealth_active") and target_player.is_stealth_active():
		return minf(detection_range, maxf(MELEE_REACH, detection_range * STEALTH_RANGE_SCALE))
	return detection_range

func _patrol(delta: float) -> void:
	_enter_if_changed("patrol")
	position.x += _patrol_direction * move_speed * 0.45 * delta
	if absf(position.x - home.x) >= patrol_radius:
		_patrol_direction *= -1.0

func _begin_warning() -> void:
	attack_kind = "slash" if kind == "melee" else "bolt"
	if kind == "guardian":
		attack_kind = "slam" if _next_slam else "bolt"
		_next_slam = not _next_slam
	warning_duration = 1.15 if attack_kind == "slam" else 0.85
	locked_origin = position + Vector2(0, -36)
	locked_target = target_player.position + Vector2(0, -29)
	if attack_kind == "slash":
		var side := -1.0 if locked_target.x < position.x else 1.0
		locked_target = position + Vector2(side * 85.0, -36)
	_enter("windup")
	warning_started.emit(attack_kind)

func hit(amount: int = 1) -> void:
	if health <= 0 or not attack_enabled:
		return
	health -= maxi(1, amount)
	_hurt_time = 0.14
	if health <= 0:
		stop_combat()
		state = "dead"
		for child in get_children():
			if child is CollisionShape2D:
				child.set_deferred("disabled", true)
		destroyed.emit(self)
	queue_redraw()

func stop_combat() -> void:
	attack_enabled = false
	attack_kind = ""
	if health > 0:
		_enter("idle")
	queue_redraw()

func warning_rect() -> Rect2:
	if attack_kind == "slam":
		return Rect2(Vector2(locked_target.x - 105, home.y - 92), Vector2(210, 92))
	var left := minf(locked_origin.x, locked_target.x) - 24
	return Rect2(Vector2(left, home.y - 82), Vector2(absf(locked_origin.x - locked_target.x) + 48, 82))

func _enter(value: String) -> void:
	state = value
	state_time = 0.0

func _enter_if_changed(value: String) -> void:
	if state != value:
		_enter(value)

var _spirit := preload("res://combat/encounters_v2/pass_spirit.gd").new()

func _draw() -> void:
	_spirit.paint(self)
