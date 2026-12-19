extends Node2D
## Driven by the host AFTER movement, BEFORE the existing bow firing branch.
## No timers, global time scaling, story flags or save writes are used here.

signal weapon_changed(weapon: String)
signal attack_started(weapon: String)
signal landed(target: Node2D, units: int)

const ORDER := ["bow", "sword", "axe"]
const TITLES := {"bow": "后羿弓", "sword": "剑", "axe": "开山斧"}
const SPECS := {
	"sword": {"windup": 0.08, "active": 0.12, "recovery": 0.16, "cooldown": 0.40, "reach": 88.0, "height": 54.0, "damage": 1},
	"axe": {"windup": 0.34, "active": 0.16, "recovery": 0.38, "cooldown": 1.00, "reach": 112.0, "height": 76.0, "damage": 3}
}
const CYCLE_ACTION := "weapons_v2_cycle"
const HIT_MASK := 2 # Same target layer as bullet.tscn.
const WALL_MASK := 1 # Terrain and ability gates.
const AXE_VISUAL_SCRIPT := preload("res://combat/weapons_v2/axe_visual.gd")

var host: CharacterBody2D
var selected := "axe"
var owned := {"sword": false, "axe": false}
var phase := "idle"
var cooldown := 0.0
var attack_count := 0
var hit_count := 0
var last_damage := 0
var swing_direction := 1
var _elapsed := 0.0
var _hit_ids: Dictionary = {}
var _release_required := false
var _was_blocked := false
var _sparks: Array[Dictionary] = []
var _shape := RectangleShape2D.new()
var _axe_visual: Node2D

func setup(player: CharacterBody2D) -> void:
	host = player
	z_index = 5
	if not is_instance_valid(_axe_visual):
		_axe_visual = AXE_VISUAL_SCRIPT.new()
		add_child(_axe_visual)
	# Axe uses the campaign control mapping; bow and sword keep their existing keys.

func _register_selection() -> void:
	if InputMap.has_action(CYCLE_ACTION):
		return # Never replace another integration's bindings.
	InputMap.add_action(CYCLE_ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	InputMap.action_add_event(CYCLE_ACTION, key)
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_RIGHT_SHOULDER
	InputMap.action_add_event(CYCLE_ACTION, button)

func is_owned(weapon: String) -> bool:
	if weapon == "bow":
		return is_instance_valid(host) and bool(host.can_shoot)
	return bool(owned.get(weapon, false))

func set_owned(weapon: String, value: bool) -> void:
	# Bow remains exclusively owned by the existing can_shoot acquisition logic.
	if not owned.has(weapon):
		return
	owned[weapon] = value
	if not value and selected == weapon:
		cancel()
		weapon_changed.emit(selected)

func select_weapon(weapon: String) -> bool:
	if not ORDER.has(weapon) or not is_owned(weapon) or _blocked():
		return false
	if phase != "idle" or cooldown > 0.0:
		return false # A swap must never skip recovery or shorten cooldown.
	if weapon != selected:
		selected = weapon
		_release_required = Input.is_action_pressed("shoot")
		weapon_changed.emit(selected)
		queue_redraw()
	return true

func cycle_weapon() -> void:
	for offset in range(1, ORDER.size() + 1):
		var candidate: String = ORDER[(ORDER.find(selected) + offset) % ORDER.size()]
		if is_owned(candidate):
			select_weapon(candidate)
			return

func _blocked() -> bool:
	return not is_instance_valid(host) or not is_inside_tree() or get_tree().paused or host.controls_frozen

func allows_bow_fire() -> bool:
	return selected == "bow" and is_owned("bow") and not _blocked() and not _release_required and not Input.is_action_just_pressed(CYCLE_ACTION)

func cancel() -> void:
	phase = "idle"
	_elapsed = 0.0
	_hit_ids.clear()
	_release_required = true
	# Retain cooldown: closing a menu / teleporting must not bypass it.
	queue_redraw()

func advance(delta: float, suppress_actions: bool = false) -> void:
	if not InputMap.has_action("axe_attack"):
		return
	if _blocked() or suppress_actions:
		cancel()
		_was_blocked = true
		return
	if _was_blocked:
		_was_blocked = false
		_release_required = true
	for index in range(_sparks.size() - 1, -1, -1):
		_sparks[index].life -= delta
		if _sparks[index].life <= 0.0:
			_sparks.remove_at(index)
	cooldown = maxf(0.0, cooldown - delta)
	if not Input.is_action_pressed("axe_attack"):
		_release_required = false
	if not is_owned(selected):
		cancel()
		return
	if phase == "idle":
		if selected == "axe" and Input.is_action_pressed("axe_attack") and not _release_required and cooldown <= 0.0:
			start_attack()
	else:
		var spec: Dictionary = SPECS[selected]
		var previous := _elapsed
		_elapsed += delta
		var active_end: float = spec.windup + spec.active
		# Crossing a short active interval still samples once on a slow frame.
		if _elapsed >= float(spec.windup) and previous < active_end:
			_sample_hits(spec)
		if _elapsed >= active_end + float(spec.recovery):
			phase = "idle"
		elif _elapsed >= active_end:
			phase = "recovery"
		elif _elapsed >= float(spec.windup):
			phase = "active"
	queue_redraw()

func start_attack() -> bool:
	if _blocked() or _release_required or phase != "idle" or cooldown > 0.0 or not SPECS.has(selected) or not is_owned(selected):
		return false
	swing_direction = 1 if host.facing >= 0 else -1 # Locked for the whole swing.
	_elapsed = 0.0
	_hit_ids.clear()
	phase = "windup"
	cooldown = SPECS[selected].cooldown
	attack_count += 1
	attack_started.emit(selected)
	queue_redraw()
	return true

func _sample_hits(spec: Dictionary) -> void:
	var origin := host.global_position + Vector2(0, -32)
	_shape.size = Vector2(spec.reach - 12.0, spec.height)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _shape
	query.transform = Transform2D(0.0, origin + Vector2(swing_direction * (spec.reach + 12.0) * 0.5, 0))
	query.collision_mask = HIT_MASK
	query.exclude = [host.get_rid()]
	var space := host.get_world_2d().direct_space_state
	# Larger than the intended encounter size; bounded to keep query work predictable.
	for result in space.intersect_shape(query, 128):
		var target := result.collider as Node2D
		if not is_instance_valid(target) or target.is_queued_for_deletion() or not target.is_visible_in_tree() or not target.has_method("hit"):
			continue
		var id := target.get_instance_id()
		if _hit_ids.has(id) or (target.global_position.x - origin.x) * swing_direction < 0.0:
			continue
		var aim_point: Vector2 = target.global_position + Vector2(0, -32) if target.is_in_group("encounters_v2_enemy") else target.global_position
		var ray := PhysicsRayQueryParameters2D.create(origin, aim_point, WALL_MASK, [host.get_rid(), target.get_rid()])
		if not space.intersect_ray(ray).is_empty():
			continue # No damage through solid terrain / closed gates.
		_hit_ids[id] = true # Register BEFORE callbacks can change/free the target.
		var point := target.global_position
		var units := _deliver_hit(target, int(spec.damage))
		hit_count += 1
		last_damage = units
		if _sparks.size() >= 16:
			_sparks.pop_front()
		_sparks.append({"point": point, "life": 0.24, "units": units})
		if is_instance_valid(target):
			landed.emit(target, units)

func _deliver_hit(target: Node2D, damage: int) -> int:
	# Existing zero-argument targets receive EXACTLY ONE hit(). The optional
	# shared patch adds hit(amount: int = 1) without breaking existing arrows.
	for method in target.get_method_list():
		if method.name != "hit":
			continue
		var args: Array = method.args
		var defaults: Array = method.default_args
		if args.size() == 1 and defaults.size() == 1 and int(args[0].type) == TYPE_INT:
			target.call("hit", damage)
			return damage
		break
	target.call("hit")
	return 1

func _draw() -> void:
	if not is_instance_valid(host):
		return
	var origin := Vector2(0, -32)
	var tint := Color("9be9f0") if selected == "sword" else Color("ffbe69")
	if selected != "bow" and is_owned(selected):
		var direction: int = swing_direction if phase != "idle" else host.facing
		var angle := -1.1
		if phase != "idle":
			var spec: Dictionary = SPECS[selected]
			var sweep := clampf((_elapsed - float(spec.windup)) / float(spec.active), 0.0, 1.0)
			angle = lerpf(-1.3, 1.05, sweep)
			if phase == "windup":
				draw_arc(origin, 25.0, -2.3, -0.7, 16, Color(tint, 0.65), 2.0, true)
			if phase == "active":
				var reach: float = spec.reach
				var arc_start := -1.0 if direction > 0 else PI - 1.0
				draw_arc(origin, reach * 0.82, arc_start, arc_start + 1.8, 24, Color(tint, 0.65), 7.0, true)
		if selected == "sword":
			var tip := origin + Vector2(cos(angle) * direction, sin(angle)) * 68.0
			draw_line(origin, tip, Color("9a7955"), 5.0, true)
			draw_line(origin.lerp(tip, 0.28), tip, tint, 7.0, true)
			draw_circle(tip, 3.0, Color("f3ffff"))
	for spark in _sparks:
		var point := to_local(spark.point)
		var life: float = spark.life / 0.24
		for index in 8:
			var vector := Vector2.from_angle(index * TAU / 8)
			draw_line(point + vector * (10.0 + (1.0-life)*15.0), point + vector * (25.0 + (1.0-life)*25.0), Color(tint, life), 3.0, true)
		draw_string(ThemeDB.fallback_font, point + Vector2(-6, -30 - (1.0-life)*20), "-%d" % spark.units, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("fff0ca"))
