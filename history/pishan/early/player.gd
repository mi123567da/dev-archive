extends CharacterBody2D

signal interact_requested
signal bullet_fired(bullet)

const WALK_SPEED := 390.0
const JUMP_SPEED := -590.0
const GRAVITY := 1450.0
const FLOOR_SNAP_LENGTH := 12.0
const WALL_CLING_DURATION := 0.20
const WALL_SLIDE_SPEED := 140.0
const WALL_JUMP_PUSH := 200.0
const WALL_CONTROL_LOCK_DURATION := 0.10
const FIRE_INTERVAL := 0.14
const BULLET_SCENE := preload("res://bullet.tscn")
const HERO_ACTOR_SCRIPT := preload("res://seedance_actor.gd")
const HERO_VISUAL_SCALE := Vector2(72.0/410.0, 72.0/410.0)

var can_shoot := false
var facing := 1
var fire_cooldown := 0.0
var shots_fired := 0
var controls_frozen := false:
	set(value):
		var was_frozen := controls_frozen
		controls_frozen = value
		if value:
			_wall_control_lock = 0.0
			_wall_push_direction = 0
			if is_instance_valid(hero_rig):
				hero_rig.pause_motion()
		elif was_frozen:
			# Menu input must not become a fresh jump after gameplay resumes.
			_suppress_gameplay_actions_once = true
var visual: Node2D
var hero_rig: Node2D
var jumps_used := 0
var _drop_platforms: Array[Dictionary] = []
var _suppress_gameplay_actions_once := false
var _wall_cling_time := 0.0
var _wall_control_lock := 0.0
var _wall_direction := 0
var _wall_push_direction := 0
var _wall_contact_id := 0

func _ready() -> void:
	add_to_group("player")
	floor_snap_length = FLOOR_SNAP_LENGTH
	floor_max_angle = deg_to_rad(52.0)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(30, 58)
	collision.shape = shape
	collision.position = Vector2(0, -29)
	add_child(collision)
	visual = Node2D.new()
	visual.name = "HeroVisual"
	# Parts were authored facing left. Reflect the whole rig around its foot origin.
	visual.scale = Vector2(-HERO_VISUAL_SCALE.x, HERO_VISUAL_SCALE.y)
	add_child(visual)
	hero_rig = HERO_ACTOR_SCRIPT.new()
	hero_rig.name = "SeedanceActor"
	visual.add_child(hero_rig)

func _physics_process(delta: float) -> void:
	var suppress_actions := _suppress_gameplay_actions_once
	_suppress_gameplay_actions_once = false
	if controls_frozen:
		velocity = Vector2.ZERO
		hero_rig.pause_motion()
		return
	var horizontal := Input.get_axis("move_left", "move_right")
	_wall_control_lock = maxf(0.0, _wall_control_lock - delta)
	velocity.x = _wall_push_direction * WALL_JUMP_PUSH if _wall_control_lock > 0.0 else horizontal * WALK_SPEED
	velocity.y += GRAVITY * delta
	var on_floor_before_move := is_on_floor()
	if on_floor_before_move:
		jumps_used = 0
		_clear_wall_contact()
	elif _wall_direction != 0 and horizontal * _wall_direction > 0.01:
		_wall_cling_time = maxf(0.0, _wall_cling_time - delta)
		if _wall_cling_time > 0.0:
			velocity.y = 0.0
		else:
			velocity.y = minf(velocity.y, WALL_SLIDE_SPEED)
	else:
		_wall_direction = 0
		_wall_cling_time = 0.0
	if not suppress_actions and Input.is_action_just_pressed("jump"):
		if Input.is_action_pressed("move_down") and on_floor_before_move and _begin_drop_through():
			# Dropping is not an air jump and must not grant a second jump mid-fall.
			jumps_used = 2
			velocity.y = maxf(velocity.y, 1.0)
		elif not on_floor_before_move and _wall_direction != 0 and _wall_cling_time > 0.0:
			_wall_push_direction = -_wall_direction
			_wall_control_lock = WALL_CONTROL_LOCK_DURATION
			velocity = Vector2(_wall_push_direction * WALL_JUMP_PUSH, JUMP_SPEED)
			_clear_wall_contact()
		elif on_floor_before_move:
			jumps_used = 1
			velocity.y = JUMP_SPEED
		elif jumps_used < 2:
			jumps_used += 1
			velocity.y = JUMP_SPEED

	if absf(horizontal) > 0.01:
		facing = 1 if horizontal > 0 else -1
		visual.scale.x = -facing * HERO_VISUAL_SCALE.x
	move_and_slide()
	if is_on_floor():
		jumps_used = 0
	elif on_floor_before_move and jumps_used == 0:
		# Walking off an edge leaves one, not two, air jumps available.
		jumps_used = 1
	_update_wall_contact(horizontal)
	_cleanup_drop_platforms()
	hero_rig.update_motion(is_on_floor(),velocity.x,velocity.y,_wall_direction != 0,delta)

	if not suppress_actions and Input.is_action_just_pressed("interact"):
		interact_requested.emit()
	fire_cooldown = maxf(0.0, fire_cooldown - delta)
	if not suppress_actions and can_shoot and Input.is_action_pressed("shoot") and fire_cooldown <= 0.0:
		fire()
		fire_cooldown = FIRE_INTERVAL

func suppress_gameplay_actions_once() -> void:
	_suppress_gameplay_actions_once = true

func reset_air_jumps() -> void:
	"""Call after teleport/fall recovery to clear jump and temporary platform state."""
	jumps_used = 0
	velocity = Vector2.ZERO
	_clear_wall_contact()
	_wall_control_lock = 0.0
	_wall_push_direction = 0
	for drop_state in _drop_platforms:
		var platform: StaticBody2D = drop_state.platform
		if is_instance_valid(platform):
			remove_collision_exception_with(platform)
	_drop_platforms.clear()
	if is_instance_valid(hero_rig):
		hero_rig.reset_motion()

func _clear_wall_contact() -> void:
	_wall_cling_time = 0.0
	_wall_direction = 0
	_wall_contact_id = 0

func _update_wall_contact(horizontal: float) -> void:
	if is_on_floor() or _wall_control_lock > 0.0:
		_clear_wall_contact()
		return
	for index in range(get_slide_collision_count()):
		var collision := get_slide_collision(index)
		var normal := collision.get_normal()
		var collider := collision.get_collider()
		# Floors, ceilings, ability gates and one-way ledges are never climb walls.
		if absf(normal.x) < 0.8 or not collider is StaticBody2D:
			continue
		if not bool(collider.get_meta("wall_climbable", false)):
			continue
		if bool(collider.get_meta("one_way", false)) or bool(collider.get_meta("drop_through", false)):
			continue
		var one_way_shape := false
		for child in collider.get_children():
			if (child is CollisionShape2D or child is CollisionPolygon2D) and child.one_way_collision:
				one_way_shape = true
				break
		if one_way_shape:
			continue
		var direction := -1 if normal.x > 0.0 else 1
		var contact_id: int = collider.get_instance_id()
		if horizontal * direction > 0.01:
			# Adjacent rock bodies share a continuing contact window. Only actual
			# separation (including a wall kick) permits another wall window.
			if _wall_contact_id == 0:
				_wall_cling_time = WALL_CLING_DURATION
				velocity.y = 0.0
			_wall_direction = direction
		else:
			_wall_direction = 0
			_wall_cling_time = 0.0
		_wall_contact_id = contact_id
		return
	_clear_wall_contact()

func _begin_drop_through() -> bool:
	var supported_platform: StaticBody2D
	var platform_bottom_y := 0.0
	for index in range(get_slide_collision_count() - 1, -1, -1):
		var collision := get_slide_collision(index)
		var collider := collision.get_collider()
		if not collider is StaticBody2D or not collider.is_in_group("walkable_platforms"):
			continue
		if collision.get_normal().dot(Vector2.UP) < cos(floor_max_angle) - 0.01:
			continue
		if not bool(collider.get_meta("drop_through", collider.get_meta("one_way", false))):
			continue
		supported_platform = collider
		platform_bottom_y = collision.get_position().y + float(collider.get_meta("platform_thickness", 86.0))
		break
	if supported_platform == null:
		return false
	for drop_state in _drop_platforms:
		if drop_state.platform == supported_platform:
			return true
	add_collision_exception_with(supported_platform)
	_drop_platforms.append({"platform": supported_platform, "bottom_y": platform_bottom_y})
	return true

func _cleanup_drop_platforms() -> void:
	for index in range(_drop_platforms.size() - 1, -1, -1):
		var drop_state: Dictionary = _drop_platforms[index]
		var platform: StaticBody2D = drop_state.platform
		if not is_instance_valid(platform):
			_drop_platforms.remove_at(index)
			continue
		# Remove the exception only after the whole collision shape has cleared the
		# underside at the exact point where the player started dropping.
		if global_position.y - 58.0 > float(drop_state.bottom_y) + 4.0:
			remove_collision_exception_with(platform)
			_drop_platforms.remove_at(index)

func fire() -> void:
	var bullet := BULLET_SCENE.instantiate()
	get_parent().add_child(bullet)
	bullet.global_position = global_position + Vector2(facing * 27, -36)
	bullet.direction = facing
	shots_fired += 1
	bullet_fired.emit(bullet)
