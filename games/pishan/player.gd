extends CharacterBody2D

signal interact_requested
signal bullet_fired(bullet)
signal sword_swung(hits: int)
signal axe_landed(target: Node2D, damage: int)
signal dash_started(direction: int)

const WALK_SPEED := 390.0
const SLOW_WALK_SPEED := 84.0
const RUN_SPEED := 520.0
const SPRINT_SPEED := 650.0
const DASH_SPEED := 820.0
const CRAWL_SPEED := 150.0
const DASH_SECONDS := 0.15
const SPRINT_HOLD_SECONDS := DASH_SECONDS
const RUN_TAP_WINDOW := 0.23
const SWORD_POINTER_ACTION := &"sword_pointer"
const JUMP_SPEED := -590.0
const GRAVITY := 1450.0
const LANDING_JUMP_BUFFER_DURATION := 0.105
const FLOOR_SNAP_LENGTH := 12.0
const WALL_CLING_DURATION := 0.20
const WALL_SLIDE_SPEED := 140.0
const WALL_JUMP_PUSH := 200.0
const WALL_CONTROL_LOCK_DURATION := 0.10
const FIRE_INTERVAL := 0.14
const SWORD_INTERVAL := 0.45
const SWORD_LINK_INTERVALS := [0.27, 0.29, SWORD_INTERVAL]
const SWORD_COMBO_WINDOW := 0.42
const SWORD_FLASH_SECONDS := 0.16
const BULLET_SCENE := preload("res://bullet.tscn")
const HERO_ACTOR_SCRIPT := preload("res://character/visual_v2/hero_actor_v2.gd")
const CRAWL_CYCLE_DISTANCE: float = HERO_ACTOR_SCRIPT.CRAWL_CYCLE_DISTANCE
const CRAWL_STEP_DISTANCE: float = CRAWL_CYCLE_DISTANCE / 2.0
const MOTION_FEEDBACK_SCRIPT := preload("res://character/visual_v2/hero_motion_feedback.gd")
const WEAPONS_V2_SCRIPT := preload("res://combat/weapons_v2/weapons.gd")
const HERO_VISUAL_SCALE := Vector2.ONE * HERO_ACTOR_SCRIPT.WORLD_SCALE

var weapons_v2: Node2D
var can_axe := false:
	set(value):
		can_axe = value
		if is_instance_valid(weapons_v2): weapons_v2.set_owned("axe", value)
var can_shoot := false
var facing := 1
var fire_cooldown := 0.0
var shots_fired := 0
var archery:=preload("res://bow/archery.gd").new()
var _flight_speed:=0.0
var _steered:=false
var _air_age:=0.0
var sword_combo_step := 0
var _sword_combo_left := 0.0
var _sword_buffered := false
var _sword_pressed_low := false
var _sword_pointer_presses := 0
var _sword_cooldown := 0.0
var _crawl_distance := 0.0
var _move_direction := 0
var _move_held_time := 0.0
var _released_move_direction := 0
var _run_tap_left := 0.0
var _run_latched := false
var _sprint_held := false
var _sprint_time := 0.0
var _dash_direction := 0
var _dash_left := 0.0
var _sword_flash := 0.0
var _sword_hit := false
var _sword_direction := 1
var controls_frozen := false:
	set(value):
		var was_frozen := controls_frozen
		controls_frozen = value
		if value:
			archery.cancel()
			if is_instance_valid(weapons_v2): weapons_v2.cancel()
			_clear_sword_chain()
			_clear_speed_actions()
			_landing_jump_buffer = 0.0
			_wall_control_lock = 0.0
			_wall_push_direction = 0
			if is_instance_valid(hero_rig):
				hero_rig.pause_motion()
			if is_instance_valid(motion_feedback):
				motion_feedback.clear()
		elif was_frozen:
			# Menu input must not become a fresh jump after gameplay resumes.
			_suppress_gameplay_actions_once = true
var visual: Node2D
var hero_rig: Node2D
var motion_feedback: Node2D
var jumps_used := 0
var awaiting_spawn_contact := false
var _landing_jump_buffer := 0.0
var _drop_platforms: Array[Dictionary] = []
var _suppress_gameplay_actions_once := false
var _wall_cling_time := 0.0
var _wall_control_lock := 0.0
var _wall_direction := 0
var _wall_push_direction := 0
var _wall_contact_id := 0

func _ready() -> void:
	add_to_group("player")
	add_child(archery)
	floor_snap_length = FLOOR_SNAP_LENGTH
	floor_max_angle = deg_to_rad(52.0)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(30, 58)
	collision.shape = shape
	collision.position = Vector2(0, -29)
	add_child(collision)
	motion_feedback = MOTION_FEEDBACK_SCRIPT.new()
	motion_feedback.name = "HeroMotionFeedback"
	add_child(motion_feedback)
	visual = Node2D.new()
	visual.name = "HeroVisual"
	# Parts were authored facing left. Reflect the whole rig around its foot origin.
	visual.scale = Vector2(-HERO_VISUAL_SCALE.x, HERO_VISUAL_SCALE.y)
	add_child(visual)
	hero_rig = HERO_ACTOR_SCRIPT.new()
	hero_rig.name = "SeedanceActor"
	visual.add_child(hero_rig)
	weapons_v2 = WEAPONS_V2_SCRIPT.new()
	weapons_v2.name = "AxeCombat"
	add_child(weapons_v2)
	weapons_v2.setup(self)
	weapons_v2.set_owned("axe", can_axe)
	weapons_v2.attack_started.connect(func(weapon: String):
		if weapon == "axe" and hero_rig.has_method("play_action"): hero_rig.play_action(&"axe"))
	weapons_v2.landed.connect(func(target: Node2D, damage: int): axe_landed.emit(target, damage))

func _is_grounded() -> bool:
	# Keep the jump active while rising along a walkable slope.
	return is_on_floor() and not (jumps_used > 0 and velocity.y < 0.0
		and velocity.x * get_floor_normal().x < 0.0 and not is_on_wall())

func is_stealth_active() -> bool:
	return not controls_frozen and _is_grounded() and _wall_control_lock <= 0.0 and is_zero_approx(_dash_left) \
		and InputMap.has_action(&"crouch") and Input.is_action_pressed(&"crouch")

func _map_walk_held() -> bool:
	return InputMap.has_action(&"slow_walk") and Input.is_action_pressed(&"slow_walk") \
		and get_parent().has_signal(&"campaign_changed")

func _physics_process(delta: float) -> void:
	var suppress_actions := _suppress_gameplay_actions_once
	_suppress_gameplay_actions_once = false
	if controls_frozen:
		velocity = Vector2.ZERO
		hero_rig.pause_motion()
		return
	_sword_cooldown = maxf(0.0, _sword_cooldown - delta)
	_sword_combo_left = maxf(0.0, _sword_combo_left - delta)
	if _sword_flash > 0.0:
		_sword_flash = maxf(0.0, _sword_flash - delta)
		queue_redraw()
	var horizontal := Input.get_axis("move_left", "move_right")
	_wall_control_lock = maxf(0.0, _wall_control_lock - delta)
	_advance_speed_actions(horizontal, delta, suppress_actions)
	var dashing := not is_zero_approx(_dash_left) and _wall_control_lock <= 0.0
	var move_speed := RUN_SPEED if _run_latched else WALK_SPEED
	if _sprint_time >= SPRINT_HOLD_SECONDS or is_equal_approx(_sprint_time, SPRINT_HOLD_SECONDS):
		move_speed = SPRINT_SPEED
	var crawling_before_move: bool = not dashing and is_stealth_active()
	if crawling_before_move:
		move_speed = CRAWL_SPEED
	var on_floor_before_move := _is_grounded()
	velocity.x = horizontal * move_speed
	if dashing:
		velocity.x = _dash_direction * DASH_SPEED
	if _wall_control_lock > 0.0:
		velocity.x = _wall_push_direction * WALL_JUMP_PUSH
	velocity.y += GRAVITY * delta
	# Sample the previous contact before advancing its timer so the final
	# valid tick accepts a fresh jump regardless of horizontal input.
	var can_wall_jump := not on_floor_before_move and _wall_direction != 0 and _wall_cling_time > 0.0
	if on_floor_before_move:
		jumps_used = 0
		_clear_wall_contact()
	elif _wall_direction != 0 and horizontal * _wall_direction > 0.01:
		_wall_cling_time = maxf(0.0, _wall_cling_time - delta)
		if is_zero_approx(_wall_cling_time):
			# Round off the expired window before the next tick can use it.
			_wall_cling_time = 0.0
			velocity.y = minf(velocity.y, WALL_SLIDE_SPEED)
		else:
			velocity.y = 0.0
	var jumped := false
	var down_held := Input.is_action_pressed("move_down")
	if suppress_actions or down_held:
		_landing_jump_buffer = 0.0
	if not suppress_actions and Input.is_action_just_pressed("jump"):
		_landing_jump_buffer = 0.0
		if down_held and on_floor_before_move and _begin_drop_through():
			# Dropping is not an air jump and must not grant a second jump mid-fall.
			jumps_used = 2
			velocity.y = maxf(velocity.y, 1.0)
		elif can_wall_jump:
			_wall_push_direction = -_wall_direction
			_wall_control_lock = WALL_CONTROL_LOCK_DURATION
			velocity = Vector2(_wall_push_direction * WALL_JUMP_PUSH, JUMP_SPEED)
			_dash_left = 0.0
			dashing = false
			_clear_wall_contact()
			jumped = true
		elif on_floor_before_move:
			jumps_used = 1
			velocity.y = JUMP_SPEED
			jumped = true
		elif jumps_used < 2:
			jumps_used += 1
			velocity.y = JUMP_SPEED
			jumped = true
		elif not down_held and velocity.y > 0.0:
			# Only save a descending press that could not spend an air jump.
			_landing_jump_buffer = LANDING_JUMP_BUFFER_DURATION
	elif _landing_jump_buffer > 0.0:
		if on_floor_before_move:
			# Contact was confirmed on the previous tick. Use the normal takeoff.
			_landing_jump_buffer = 0.0
			jumps_used = 1
			velocity.y = JUMP_SPEED
			jumped = true
		else:
			_landing_jump_buffer = maxf(0.0, _landing_jump_buffer - delta)

	# Standing jump travels forward. Releasing a movement key retains momentum.
	# Down in flight brakes for short ledges. Steering and wall kicks always win.
	if jumped:
		_steered=absf(horizontal)>.04
		_air_age=0.0
		if can_wall_jump:
			_flight_speed=float(_wall_push_direction)*335.0
		elif dashing:_flight_speed=velocity.x
		elif _steered:_flight_speed=horizontal*maxf(move_speed,425.0)
		else:_flight_speed=facing*318.0
	elif on_floor_before_move:
		_flight_speed=0.0
		if jumps_used == 0 and not dashing and not _sprint_held and not crawling_before_move \
				and _wall_control_lock <= 0.0 and _map_walk_held():
			velocity.x = clampf(velocity.x, -SLOW_WALK_SPEED, SLOW_WALK_SPEED)
	if not is_zero_approx(_flight_speed) or jumped:
		_air_age+=delta
		if not dashing and _wall_control_lock<=0.0:
			if down_held and absf(horizontal)<.04:
				_flight_speed=move_toward(_flight_speed,0.0,2200.0*delta)
			elif absf(horizontal)>.04:
				_steered=true
				var requested:=horizontal*maxf(move_speed,425.0)
				_flight_speed=move_toward(_flight_speed,requested,delta*(5600.0 if requested*_flight_speed<0 else 3500.0))
			elif _air_age>.16:
				_flight_speed=move_toward(_flight_speed,0.0,delta*(190.0 if _steered else 240.0))
			velocity.x=_flight_speed
	var motion_direction := float(_dash_direction) if dashing else horizontal
	# On a neutral kick the former wall is behind us once the foot lets go.
	# Keep the initial planted pose turned toward it via pose_facing below.
	if _wall_control_lock > 0.0 and absf(horizontal) <= 0.01:
		motion_direction = float(_wall_push_direction)
	if absf(motion_direction) > 0.01:
		facing = 1 if motion_direction > 0 else -1
	var pre_slide_vertical := velocity.y
	var before_move := global_position
	move_and_slide()
	var grounded := _is_grounded()
	if awaiting_spawn_contact and not suppress_actions and (grounded or jumped):
		awaiting_spawn_contact = false
	if grounded or is_on_wall():_flight_speed=0.0
	if dashing and is_on_wall():
		_dash_left = 0.0
	var impact_speed := pre_slide_vertical if grounded and not on_floor_before_move else 0.0
	motion_feedback.advance(delta, jumped, impact_speed)
	motion_feedback.contact_trail(global_position, velocity, grounded, dashing, delta)
	if grounded:
		jumps_used = 0
	elif on_floor_before_move and jumps_used == 0:
		# Walking off an edge leaves one, not two, air jumps available.
		jumps_used = 1
	_update_wall_contact(motion_direction)
	_cleanup_drop_platforms()
	var stealth := is_stealth_active()
	var travel: float = absf(global_position.x - before_move.x) if absf(motion_direction) > 0.01 else 0.0
	if stealth:
		if not crawling_before_move:
			travel = 0.0
		_advance_crawl(travel)
	else:
		_crawl_distance = 0.0
		if travel > 0.0 and on_floor_before_move and grounded:
			var normal_y: float = absf(get_floor_normal().y)
			if normal_y > 0.0 and normal_y < 1.0:
				travel = minf(global_position.distance_to(before_move), travel / normal_y)
	if grounded and (stealth or hero_rig.ink.stoop > 0.0):
		hero_rig.ink.set_low_ground(_low_ground(), facing, delta)
	var footing: Vector3 = motion_feedback.sample_floor(self, grounded)
	hero_rig.ink.set_footing(footing, facing, delta, motion_feedback.toe_adjustment)
	hero_rig.update_motion(grounded, velocity.x, velocity.y, _wall_direction != 0, delta,
		&"crawl" if stealth else &"", travel, jumped and can_wall_jump)
	var pose_facing: int = facing
	if _wall_control_lock > 0.0 and hero_rig.sprite.animation == &"wall":
		pose_facing = -_wall_push_direction
	if visual.scale.x * pose_facing > 0.0:
		visual.scale.x = -pose_facing * HERO_VISUAL_SCALE.x
	weapons_v2.advance(delta, suppress_actions)

	if not suppress_actions and Input.is_action_just_pressed("interact"):
		interact_requested.emit()
	var sword_presses := _sword_pointer_presses
	_sword_pointer_presses = 0
	if InputMap.has_action(&"sword") and Input.is_action_just_pressed(&"sword"):
		if not _sword_pressed_low:
			sword_presses += 1
		_sword_pressed_low = false
	if not stealth and not controls_frozen and not suppress_actions and weapons_v2.phase == "idle":
		if _sword_buffered and _sword_cooldown <= 0.0:
			_sword_buffered = false
			_swing_sword()
		for press in sword_presses:
			if controls_frozen:
				break
			if _sword_cooldown <= 0.0:
				_swing_sword()
			else:
				_sword_buffered = true
	elif _sword_buffered or sword_combo_step != 0:
		_clear_sword_chain()
	fire_cooldown = maxf(0.0, fire_cooldown - delta)
	var shot:=archery.update_draw(delta,can_shoot and not suppress_actions and not controls_frozen and not stealth and hero_rig.sprite.animation!=&"hurt" and weapons_v2.phase=="idle" and sword_presses==0,facing)
	if (archery.drawing or not shot.is_empty()) and absf(archery.aim.x)>.015:
		facing=1 if archery.aim.x>0 else -1
	if not shot.is_empty():
		fire(shot)
		fire_cooldown=FIRE_INTERVAL

# Probe only the painted body's span. A slope supports the 30 px box at its
# high corner, so a rotated painting still needs the floor depth at its centre.
func _low_ground() -> Vector2:
	var normal := get_floor_normal()
	var grade := normal.x / maxf(-normal.y, 0.6)
	var query := PhysicsRayQueryParameters2D.create(global_position - Vector2(0, 2),
		global_position + Vector2(0, 22), collision_mask, [get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y > -cos(floor_max_angle):
		return Vector2(atan(grade), 15.0 * absf(grade))
	var centre: Vector2 = hit.position
	# Keep the span fixed as the high corner crosses a crest. Probe both sides
	# over the full walkable range, even where the local normal changes sharply.
	const SPAN := 30.0
	var left := _low_height(query, centre, -SPAN, grade, hit.rid)
	var right := _low_height(query, centre, SPAN, grade, hit.rid)
	return Vector2(atan2(right - left, SPAN * 2.0), centre.y - global_position.y + (left + right) / 3.0)

func _low_height(query: PhysicsRayQueryParameters2D, centre: Vector2, dx: float, grade: float, floor_rid: RID) -> float:
	var reach := absf(dx) * tan(floor_max_angle) + 1.0
	query.from = centre + Vector2(dx, -reach)
	query.to = centre + Vector2(dx, reach)
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y > -cos(floor_max_angle):
		return dx * grade
	var height: float = hit.position.y - centre.y
	# The path may continue on a different body. Discard a separate tier.
	if hit.rid != floor_rid and absf(height - dx * grade) > 9.0:
		return dx * grade
	return height

func _advance_crawl(travel: float) -> void:
	var previous_step := floori(_crawl_distance / CRAWL_STEP_DISTANCE)
	_crawl_distance = fmod(_crawl_distance + travel, CRAWL_CYCLE_DISTANCE)
	if floori(_crawl_distance / CRAWL_STEP_DISTANCE) != previous_step:
		get_tree().call_group(&"crawl_step_listeners", &"on_crawl_step")

func _input(event: InputEvent) -> void:
	if not controls_frozen:archery.observe(event)
	if not event.is_pressed() or controls_frozen or not InputMap.has_action(&"crouch"):
		return
	if event.is_action_pressed(&"sword"):
		_sword_pressed_low = is_stealth_active()
	elif event.is_action_pressed(&"crouch") and is_stealth_active():
		_clear_sword_chain()

func _unhandled_input(event: InputEvent) -> void:
	if not controls_frozen and event is InputEventMouseButton and event.is_action_pressed(SWORD_POINTER_ACTION):
		if not is_stealth_active():
			_sword_pointer_presses = mini(_sword_pointer_presses + 1, 2)
		get_viewport().set_input_as_handled()

func suppress_gameplay_actions_once() -> void:
	archery.cancel()
	_suppress_gameplay_actions_once = true
	_clear_sword_chain()
	_clear_speed_actions()
	if is_instance_valid(weapons_v2): weapons_v2.cancel()

func reset_air_jumps() -> void:
	archery.cancel()
	_flight_speed=0.0
	if is_instance_valid(weapons_v2): weapons_v2.cancel()
	awaiting_spawn_contact = true
	_sword_pressed_low = false
	jumps_used = 0
	_landing_jump_buffer = 0.0
	velocity = Vector2.ZERO
	_sword_cooldown = 0.0
	_clear_sword_chain()
	_clear_speed_actions()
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
	if is_instance_valid(motion_feedback):
		motion_feedback.clear()

func _advance_speed_actions(horizontal: float, delta: float, suppress_actions: bool) -> void:
	_dash_left = maxf(0.0, _dash_left - delta)
	_run_tap_left = maxf(0.0, _run_tap_left - delta)
	var direction := int(signf(horizontal)) if absf(horizontal) > 0.25 else 0
	if direction != _move_direction:
		if direction == 0:
			_released_move_direction = _move_direction
			_run_tap_left = RUN_TAP_WINDOW if _move_held_time <= RUN_TAP_WINDOW else 0.0
			_run_latched = false
		else:
			_run_latched = not suppress_actions and direction == _released_move_direction and _run_tap_left > 0.0
			_run_tap_left = 0.0
		_move_direction = direction
		_move_held_time = RUN_TAP_WINDOW if suppress_actions else 0.0
	if direction != 0:
		_move_held_time += delta
	var has_sprint := InputMap.has_action("sprint")
	var sprint_pressed := has_sprint and Input.is_action_pressed("sprint")
	var sprint_started := has_sprint and not _sprint_held and (sprint_pressed or Input.is_action_just_pressed("sprint"))
	if suppress_actions:
		_sprint_time = 0.0
	elif sprint_started:
		_dash_direction = direction if direction != 0 else facing
		if _wall_control_lock <= 0.0:
			_dash_left = DASH_SECONDS
			dash_started.emit(_dash_direction)
	elif sprint_pressed:
		_sprint_time += delta
	else:
		_sprint_time = 0.0
	_sprint_held = sprint_pressed

func _clear_speed_actions() -> void:
	_crawl_distance = 0.0
	_move_direction = 0
	_move_held_time = 0.0
	_released_move_direction = 0
	_run_tap_left = 0.0
	_run_latched = false
	_sprint_time = 0.0
	_sprint_held = InputMap.has_action("sprint") and Input.is_action_pressed("sprint")
	_dash_left = 0.0

func _clear_sword_chain() -> void:
	sword_combo_step = 0
	_sword_combo_left = 0.0
	_sword_buffered = false
	_sword_pointer_presses = 0
	_sword_flash = 0.0
	queue_redraw()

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
			_wall_contact_id = contact_id
		else:
			_wall_direction = 0
			_wall_cling_time = 0.0
		return
	_clear_wall_contact()

func _begin_drop_through() -> bool:
	var supported_platform: StaticBody2D
	var platform_top_y := 0.0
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
		platform_top_y = collision.get_position().y
		platform_bottom_y = platform_top_y + float(collider.get_meta("platform_thickness", 86.0))
		break
	if supported_platform == null:
		return false
	for drop_state in _drop_platforms:
		if drop_state.platform == supported_platform:
			return true
	add_collision_exception_with(supported_platform)
	_drop_platforms.append({"platform": supported_platform, "top_y": platform_top_y, "bottom_y": platform_bottom_y})
	return true

func _cleanup_drop_platforms() -> void:
	for index in range(_drop_platforms.size() - 1, -1, -1):
		var drop_state: Dictionary = _drop_platforms[index]
		var platform: StaticBody2D = drop_state.platform
		if not is_instance_valid(platform):
			_drop_platforms.remove_at(index)
			continue
		# On closely stacked ledges we may land and jump back up before the
		# head clears the underside. Restore support once the feet clear the top.
		if global_position.y - 58.0 > float(drop_state.bottom_y) + 4.0 or global_position.y < float(drop_state.top_y) - 1.0:
			remove_collision_exception_with(platform)
			_drop_platforms.remove_at(index)

func fire(shot:Dictionary={}) -> void:
	var bullet := BULLET_SCENE.instantiate()
	get_parent().add_child(bullet)
	bullet.global_position = global_position + Vector2(facing * 27, -36)
	bullet.direction = facing
	if not shot.is_empty():
		bullet.global_position=global_position+shot.start
		bullet.launch(shot)
	bullet.set_visual_owner(self)
	shots_fired += 1
	bullet_fired.emit(bullet)

func _swing_sword() -> void:
	if controls_frozen or is_stealth_active() or _sword_cooldown > 0.0:
		return
	sword_combo_step = sword_combo_step % 3 + 1 if _sword_combo_left > 0.0 else 1
	_sword_combo_left = SWORD_COMBO_WINDOW
	_sword_cooldown = SWORD_LINK_INTERVALS[sword_combo_step - 1]
	var finisher := sword_combo_step == 3
	_sword_flash = SWORD_FLASH_SECONDS
	_sword_direction = facing
	var blade := RectangleShape2D.new()
	blade.size = Vector2(96, 72) if finisher else Vector2(72, 64)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = blade
	query.transform = Transform2D(0, global_position + Vector2(facing * (66 if finisher else 54), -32))
	query.collision_mask = 2
	var touched: Dictionary = {}
	for contact in get_world_2d().direct_space_state.intersect_shape(query, 16):
		var target: Node2D = contact.collider
		if not (target.is_in_group("trial_guardian") or target.is_in_group("encounters_v2_enemy")) or not target.is_visible_in_tree() or target.health <= 0:
			continue
		if touched.has(target.get_instance_id()):
			continue
		var aim_point: Vector2 = target.global_position + Vector2(0,-32) if target.is_in_group("encounters_v2_enemy") else target.global_position
		var ray := PhysicsRayQueryParameters2D.create(global_position + Vector2(0,-32), aim_point, 1, [get_rid()])
		if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		touched[target.get_instance_id()] = true
		target.hit(2 if finisher else 1)
	_sword_hit = not touched.is_empty()
	queue_redraw()
	sword_swung.emit(touched.size())

func _draw() -> void:
	if _sword_flash <= 0.0:
		return
	var center := Vector2(0,-32)
	var base := 0.0 if _sword_direction > 0 else PI
	var fade := _sword_flash / SWORD_FLASH_SECONDS
	var finisher := sword_combo_step == 3
	var spread := 1.16 if finisher else 0.95
	var sweep := lerpf(-spread, spread, 1.0 - fade)
	var angle := base + (-sweep if sword_combo_step == 2 else sweep)
	var tip := center + Vector2.from_angle(angle) * (108.0 if finisher else 86.0)
	var tint := Color("ffc572") if finisher else (Color("ffe3a1") if _sword_hit else Color("c4e5ec"))
	tint.a = fade
	draw_arc(center, 96.0 if finisher else 75.0, base - spread, base + spread, 18, tint, 5.0 if finisher else 3.0, true)
	draw_line(center, tip, tint, 7.0 if finisher else 5.0, true)
	draw_line(center-Vector2(0,7), center+Vector2(0,7), Color("c49d62"), 4.0, true)
