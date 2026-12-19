extends Control
## res://ui_v2/gray_view.gd   —   同一局游戏的只读绘制层。
## SessionUI 成员   var gray_view := preload("res://ui_v2/gray_view.gd").new()
## _ready() 末尾    ui_root.add_child(gray_view)
##                 gray_view.configure(self)
## 主控收到一次有效 F3 后调用 gray_view.toggle()，或直接设置 gray_view.enabled。
## 可在现有 _window_input 的 F11 判断前统一分发，避免古道先消费 _input。
## 本层不订阅按键、不创建物理对象，不改变相机、原图层或角色的状态。

const SKY := Color("22262b")
const INK := Color("101318")
const ROCK := Color("51565d")
const EDGE := Color("c4cbd0")
const CHALK := Color("f7f8f6")
const FAR := Color("a1aab5")
const ACTION := Color("85dfd3")
const GUIDE := Color("ffdb8c")
const DANGER := Color("ff8174")
const FAINT := Color("a1aab52b")

var enabled := false:
	set(value):
		enabled = value
		set_process(value)
		if is_inside_tree():
			_refresh()

var _session: Node
var _world: Node2D
var _space := Transform2D.IDENTITY
var _view := Rect2()
var _font: Font
var _bounds := {} # StaticBody2D instance ID -> local union including both split states.

func configure(session: Node) -> void:
	_session = session
	_bounds.clear()
	if is_inside_tree():
		_refresh()

func toggle() -> bool:
	enabled = not enabled
	return enabled

func _ready() -> void:
	name = "GrayView"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(enabled)
	_refresh()

func _process(_delta: float) -> void:
	_refresh()

func _refresh() -> void:
	var show_layer := false
	if enabled and is_instance_valid(_session):
		if _session.page == "lotus":
			var cave: Node2D = _session._cave
			show_layer = is_instance_valid(cave) and cave.is_visible_in_tree() and cave.mode == "travel"
			# The room, its artwork and its own bow reticle are children of ui_root.
			z_index = 200
		elif _session.page == "game":
			var world: Node2D = _session.map
			show_layer = is_instance_valid(world) and world.is_visible_in_tree() and not (
				world.session_paused or world.map_open or world.controls.settings_open or _session._chapter_active())
			# This CanvasLayer is above the map. Keep the real HUD and buttons over us.
			z_index = -1
	visible = show_layer
	if show_layer:
		queue_redraw()

func _draw() -> void:
	if not enabled or not is_instance_valid(_session) or size.x <= 0.0 or size.y <= 0.0:
		return
	var cave: Node2D = _session._cave if _session.page == "lotus" else null
	if is_instance_valid(cave):
		if cave.mode != "travel" or cave.room.is_empty(): return
	elif _session.page != "game" or not is_instance_valid(_session.map.player):
		return
	if _world != _session.map:
		_world = _session.map
		_bounds.clear()
	_font = get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), SKY)
	# Sample after Camera2D smoothing/zoom. Map points are global, cave points local.
	# Both sides of this equation include their own CanvasLayer, including letterboxing.
	var inverse_ui := get_global_transform_with_canvas().affine_inverse()
	_space = inverse_ui * (cave.get_global_transform_with_canvas() if cave else _world.get_canvas_transform())
	_view = _space.affine_inverse() * Rect2(Vector2.ZERO, size)
	draw_set_transform_matrix(_space)
	if cave:
		_draw_cave(cave)
	else:
		_draw_surface()
	draw_set_transform_matrix(Transform2D.IDENTITY)

func _grid(rect: Rect2) -> void:
	var start := (rect.position / 96.0).ceil() * 96.0
	for i in ceili(rect.size.x / 96.0):
		var x := start.x + i * 96.0
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(EDGE, 0.048), 1.0)
	for i in ceili(rect.size.y / 96.0):
		var y := start.y + i * 96.0
		draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), Color(EDGE, 0.048), 1.0)

func _label(at: Vector2, text: String, color := CHALK, pt := 15) -> void:
	var width := ceilf(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pt).x)
	var corner := at - Vector2(width * 0.5, pt * 0.65)
	draw_rect(Rect2(corner - Vector2(6, 2), Vector2(width + 12, pt * 1.3 + 4)), Color(INK, 0.91))
	draw_string(_font, corner + Vector2(0, pt * 0.65 + (_font.get_ascent(pt) - _font.get_descent(pt)) * 0.5),
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, pt, color)

func _chevron(at: Vector2, direction: Vector2, radius: float, color: Color) -> void:
	var flank := direction.orthogonal() * radius
	var base := at - direction * radius * 0.55
	draw_polyline(PackedVector2Array([base + flank, at + direction * radius * 0.55, base - flank]), color, 2.5, true)

func _diamond(at: Vector2, radius: float, color: Color) -> void:
	var x := Vector2.RIGHT * radius
	var y := Vector2.DOWN * radius * 1.2
	var outline := PackedVector2Array([at - x, at - y, at + x, at + y])
	draw_colored_polygon(outline, INK)
	outline.append(outline[0])
	draw_polyline(outline, color, 2.4, true)
	draw_circle(at, radius * 0.35, color, true, -1, true)

func _door(foot: Vector2, color: Color, locked := false) -> void:
	var rect := Rect2(foot - Vector2(26, 86), Vector2(52, 86))
	draw_rect(rect, Color(color, 0.08))
	draw_polyline(PackedVector2Array([foot + Vector2(-26, 0), rect.position, foot + Vector2(26, -86), rect.end]), color, 3, true)
	draw_line(foot - Vector2(32, 0), foot + Vector2(32, 0), color, 3.0)
	if locked:
		draw_line(rect.position, rect.end, color, 2.5, true)
		draw_line(foot + Vector2(26, -86), foot - Vector2(26, 0), color, 2.5, true)
	else:
		_diamond(foot - Vector2(0, 69), 8, color)

# Bounds only accelerate rejection. Geometry, enabled shapes, collision layers and
# temporary drop-through exceptions always come from this frame's physical bodies.
func _body_bounds(body: StaticBody2D) -> Rect2:
	var id := body.get_instance_id()
	if _bounds.has(id):
		return _bounds[id]
	var rect := Rect2()
	for node in body.get_children():
		var part := Rect2()
		if node is CollisionPolygon2D:
			var poly: PackedVector2Array = node.polygon
			if poly.is_empty(): continue
			part.position = poly[0]
			for point in poly: part = part.expand(point)
		elif node is CollisionShape2D and node.shape:
			part = node.shape.get_rect()
		else:
			continue
		part = node.transform * part
		rect = rect.merge(part) if rect.has_area() else part
	_bounds[id] = rect
	return rect

func _body(body: StaticBody2D, ignored := false, accent := Color.TRANSPARENT) -> void:
	if not is_instance_valid(body) or body.is_queued_for_deletion() or not body.collision_layer:
		return
	if not _view.intersects(body.global_transform * _body_bounds(body)): return
	for node in body.get_children():
		if not (node is CollisionPolygon2D or node is CollisionShape2D) or node.disabled:
			continue
		var one_way: bool = node.one_way_collision
		var line := CHALK if one_way else EDGE
		var fill := Color("777e85") if one_way else ROCK
		if accent.a > 0.0:
			line = accent
			fill = INK.lerp(accent, 0.25)
		if ignored:
			line = Color(EDGE, 0.4)
			fill = Color(fill, 0.32)
		draw_set_transform_matrix(_space * node.global_transform)
		if node is CollisionPolygon2D:
			var poly: PackedVector2Array = node.polygon
			if poly.size() < 3: continue
			if node.build_mode == CollisionPolygon2D.BUILD_SOLIDS:
				draw_colored_polygon(poly, fill)
			# In screen coordinates, the edge normal pointing up depends on winding.
			var sign_x := -1.0 if Geometry2D.is_polygon_clockwise(poly) else 1.0
			var tops := PackedVector2Array()
			for i in poly.size():
				var segment := poly[i] - poly[i - 1]
				if segment.x * sign_x > absf(segment.y) * 0.77:
					tops.append(poly[i - 1])
					tops.append(poly[i])
			var border := poly.duplicate()
			border.append(poly[0])
			draw_polyline(border, Color(line, line.a * 0.48), 1.3, true)
			if not tops.is_empty():
				draw_multiline(tops, line, 2.7, true)
		elif node.shape is RectangleShape2D:
			var box: Rect2 = node.shape.get_rect()
			draw_rect(box, fill)
			draw_rect(box, line, 2.0)
			draw_line(box.position, Vector2(box.end.x, box.position.y), line, 3)
		elif node.shape is CircleShape2D:
			draw_circle(Vector2.ZERO, node.shape.radius, fill, true, -1, true)
			draw_circle(Vector2.ZERO, node.shape.radius, line, false, 2.5, true)
	draw_set_transform_matrix(_space)

func _draw_surface() -> void:
	_grid(_view)
	var player: CharacterBody2D = _world.player
	var room: Node2D = _world._active_encounter if _world.trial_active else null
	if is_instance_valid(room):
		_trial(room)
	else:
		var ignored := player.get_collision_exceptions()
		var shelves: Array[StaticBody2D] = []
		for body in get_tree().get_nodes_in_group(&"walkable_platforms"):
			if not body is StaticBody2D or not _world.is_ancestor_of(body): continue
			if body.get_meta(&"one_way", false):
				shelves.append(body)
			else:
				_body(body)
		for body in shelves: _body(body, body in ignored)
		_mechanisms()
		_waypoints()
	for shot in get_tree().get_nodes_in_group(&"bullet"):
		if shot.is_queued_for_deletion() or shot.get_parent() != (room if room else _world): continue
		if not _view.grow(200).has_point(shot.global_position): continue
		var velocity: Vector2 = shot.velocity if shot.live_arrow else Vector2(shot.SPEED * shot.direction, 0)
		_arrow(shot.global_position, velocity, shot.arrow_gravity, shot.LIFETIME - shot.remaining, player.archery)
	_hero(player, null, room)
	_prediction(player.archery)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var unit := clampf(minf(size.x / 1280.0, size.y / 720.0), 0.82, 1.6)
	_label(Vector2(67 * unit, size.y - 31 * unit), "F3  灰模", EDGE, roundi(16 * unit))

func _mechanisms() -> void:
	var split: Node2D = _world.central_split
	if split.opened:
		var flow: Rect2 = split.flow
		draw_rect(flow, Color(ACTION, 0.09))
		for side in [-1, 1]:
			var top := Vector2(flow.get_center().x + side * flow.size.x * 0.31, flow.position.y)
			for i in floori(flow.size.y / 90):
				_chevron(top + Vector2(0, i * 90 + 45), Vector2(0, side), 8, Color(ACTION, 0.6))
	elif split.seam.visible:
		var seam: PackedVector2Array = split.seam.global_transform * split.seam.points
		if seam.size() >= 2: draw_dashed_line(seam[0], seam[1], FAINT, 3, 16)
	var strike: Node2D = _world._summit_strike
	if strike.visible and strike._channel.size() > 1:
		var count := clampi(ceili(strike._channel.size() * strike._age / 0.32), 2, strike._channel.size())
		draw_polyline(strike.global_transform * strike._channel.slice(0, count), GUIDE, 4, true)

	var stone: StaticBody2D = _world.forge_path.stone
	if stone.collision_layer and _view.grow(110).has_point(stone.global_position):
		_body(stone, false, GUIDE)
		var p := stone.global_position
		draw_polyline(PackedVector2Array([p + Vector2(8, -45), p - Vector2(9, 2), p + Vector2(7, 3), p + Vector2(-13, 45)]), GUIDE, 3, true)
		_label(p - Vector2(0, 70), "斧纹试石", GUIDE)

	var bridge: Node2D = _world.bow_bridge
	if bridge._deck.collision_layer == 0:
		# A raised or falling bridge has no support yet. Trace the actual hinge pose.
		var boards: PackedVector2Array = bridge._timber.global_transform * bridge._timber.points
		for i in range(1, boards.size()):
			draw_dashed_line(boards[i - 1], boards[i], Color(EDGE, 0.48), 4, 12)
		if bridge._lock.collision_layer:
			draw_line(boards[-1], bridge._lock.global_position, FAINT, 1.5, true)
			_target(bridge._lock, "索桥金锁")
		else:
			_label(boards[1] - Vector2(0, 35), "索桥下落中", EDGE)
	var lantern: Node2D = _world._east_lantern
	if is_instance_valid(lantern):
		if lantern._target.collision_layer:
			_target(lantern._target, "风灯")
		else:
			_diamond(lantern._target.global_position, 11, ACTION)
			var step: Vector2 = lantern._step.global_position
			_chevron(step - Vector2(0, 24), Vector2.DOWN, 10, ACTION)

func _target(body: StaticBody2D, title: String) -> void:
	if not _view.grow(100).has_point(body.global_position): return
	_body(body, false, GUIDE)
	draw_circle(body.global_position, 9, GUIDE, false, 2.0, true)
	draw_circle(body.global_position, 3, GUIDE, true, -1, true)
	_label(body.global_position - Vector2(0, 44), title, GUIDE)

func _waypoints() -> void:
	var destination: String = _world.current_destination()
	var near: String = _world.nearby_landmark()
	var area := _view.grow(140)
	for key: String in _world.landmarks:
		var foot: Vector2 = _world.landmarks[key]
		if not area.has_point(foot): continue
		var color := GUIDE if key == destination else (ACTION if key == near else EDGE)
		if "portal" in key:
			_door(foot, color)
		else:
			draw_line(foot, foot - Vector2(0, 86), Color(color, 0.45), 2)
			_diamond(foot - Vector2(0, 85), 10, color)
		_label(foot - Vector2(0, 115), _world.LANDMARK_NAMES.get(key, key), color)
	for entry: Vector2 in [_world.trial_entry, _world.sword_entry]:
		if not area.has_point(entry): continue
		var ready: bool = entry == _world.sword_entry or _world.has_bow
		_door(entry, ACTION if ready else FAR, not ready)
		_label(entry - Vector2(0, 108), "剑术切磋" if entry == _world.sword_entry else "镇山阵眼", EDGE)
	var guide: Node2D = _session.trail_guide
	if not is_instance_valid(guide) or not guide.visible: return
	if guide.drop_ahead:
		if guide._drop_point.is_finite():
			draw_dashed_line(_world.player.global_position, guide._drop_point, GUIDE, 2, 7)
			_chevron(guide._drop_point - Vector2(0, 12), Vector2.DOWN, 9, GUIDE)
		return
	var path: PackedVector2Array = guide._points
	var distance := -float(guide._progress)
	for i in range(1, path.size()):
		distance += path[i - 1].distance_to(path[i])
		if distance > guide.LOOKAHEAD: break
		if distance > 32.0:
			_chevron(path[i] - Vector2(0, 10), path[i - 1].direction_to(path[i]), 5, GUIDE)

func _trial(room: Node2D) -> void:
	for body in room.get_children():
		if not body is StaticBody2D or body == room.guardian or body.is_queued_for_deletion(): continue
		_body(body, false, GUIDE if body == room.gate else Color.TRANSPARENT)
	var exit_at: Vector2 = room._return_marker
	_door(exit_at, ACTION)
	_label(exit_at - Vector2(0, 110), "返回", ACTION)
	var guardian: StaticBody2D = room.guardian
	var p := guardian.global_position
	if guardian.visible and guardian.health > 0:
		_body(guardian, false, CHALK if guardian._hit_flash > 0.0 else DANGER)
		_diamond(p, 15, DANGER)
		var progress := clampf(room.attack_phase / room.TELEGRAPH_SECONDS, 0.0, 1.0)
		draw_arc(p, 40, -PI / 2, -PI / 2 + TAU * maxf(progress, 0.001), 44, GUIDE, 4, true)
		_label(p - Vector2(0, 65), "阵眼  %d" % guardian.health, DANGER)
	elif room.trial_won:
		_diamond(p, 13, ACTION)
		_label(p - Vector2(0, 52), "再挑战", ACTION)
		_chevron(p + Vector2(90, 9), Vector2.RIGHT, 15, ACTION)
	for data: Dictionary in room._enemy_projectiles:
		var bolt: Area2D = data.node
		if not is_instance_valid(bolt) or bolt.is_queued_for_deletion(): continue
		var at := bolt.global_position
		var direction := Vector2(float(bolt.get_meta(&"direction")), 0)
		var radius: float = bolt.get_child(0).shape.radius
		draw_line(at, at - direction * room.ENEMY_SHOT_SPEED * 0.13, Color(DANGER, 0.35), 5)
		draw_circle(at, radius, DANGER, true, -1, true)
		_chevron(at, direction, 7, INK)

func _draw_cave(cave: Node2D) -> void:
	var m: RefCounted = cave.motor
	var rect := Rect2(Vector2.ZERO, cave.SIZE)
	draw_rect(rect, SKY.lightened(0.025))
	_grid(rect)
	for i in cave.ground.size():
		# Only the first three columns define the one-way contact. The fourth is art.
		var ledge: Array = cave.ground[i]
		var left := Vector2(ledge[0], ledge[1])
		var right := left + Vector2(ledge[2], 0)
		var top := ACTION if i == m.floor_id else EDGE
		if i == m.jump_lock: top = FAR
		draw_rect(Rect2(left, Vector2(ledge[2], 16)), ROCK)
		draw_dashed_line(left + Vector2(0, 14), right + Vector2(0, 14), FAR, 1.2, 8)
		draw_line(left, right, top, 3.0)
		for tip: Vector2 in [left, right]:
			draw_line(tip, tip + Vector2(0, 8), top, 2)
	for hazard: Array in cave.stage.get("thorns", []):
		var foot := Vector2(hazard[0], hazard[1])
		var count := ceili(hazard[2] / 14.0)
		var width: float = float(hazard[2]) / count
		draw_rect(Rect2(foot - Vector2(7, 32), Vector2(hazard[2] + 14, 64)), Color(DANGER, 0.12))
		for i in count:
			var a := foot + Vector2(i * width, 0)
			draw_colored_polygon(PackedVector2Array([a, a + Vector2(width / 2, -26), a + Vector2(width, 0)]), DANGER)
	for spring: Array in cave.stage.get("springs", []):
		var at := Vector2(spring[0], spring[1])
		draw_line(at - Vector2(53, 0), at + Vector2(53, 0), ACTION, 5)
		for offset in [-24, 0, 24]: _chevron(at + Vector2(offset, -12), Vector2.UP, 7, ACTION)
	_cave_doors(cave)
	if cave.room not in cave.seeds:
		var seed: Vector2 = cave.point("seed")
		draw_circle(seed, 18, Color(GUIDE, 0.26), true, -1, true)
		_diamond(seed, 10, GUIDE)
	if cave.flags.bow:
		var rings: Array = cave.stage.get("rings", [])
		for i in rings.size():
			var pos := Vector2(rings[i][0], rings[i][1])
			var ready: bool = i == m.ready_hook or i == m.tether
			draw_circle(pos, 13, ACTION if ready else FAR, false, 3, true)
			if ready:
				draw_circle(pos, 20, Color(ACTION, 0.5), false, 1.5, true)
				draw_dashed_line(m.pos - Vector2(0, 43), pos, Color(ACTION, 0.45), 1.5, 8)
	for foe: Dictionary in cave.foes:
		var p: Vector2 = foe.pos
		if foe.gone:
			if foe.hurt > 0.0:
				draw_circle(p, 28 + 24 * (1.0 - foe.hurt), Color(CHALK, foe.hurt), false, 2.0, true)
			continue
		draw_line(foe.origin - Vector2(foe.range, 0), foe.origin + Vector2(foe.range, 0), Color(DANGER, 0.27), 2)
		draw_circle(p, 43, Color(DANGER, 0.22), false, 1.5, true)
		draw_circle(p, 28, INK, true, -1, true)
		draw_circle(p, 28, DANGER, false, 3.0, true)
		for s in [-1, 1]:
			draw_line(p + Vector2(15 * s, -8), p + Vector2(5 * s, -1), DANGER, 4.5, true)
		draw_line(p + Vector2(-5, 10), p + Vector2(5, 10), DANGER, 2)
	if m.trail.size() > 1:
		draw_polyline(m.trail, Color(EDGE, 0.25), 5.0, true)
	for arrow: Dictionary in cave.arrows:
		_arrow(arrow.pos, arrow.velocity, arrow.gravity, arrow.time, cave.archery)
	_hero(null, cave, null)
	_prediction(cave.archery)
	_label(Vector2(383, 41), "F3  灰模", EDGE, 16)
	# Use the game's bound keys, route state, map/pause hit rectangles and warp fade.
	cave.view.overlay(self, cave)

func _cave_doors(cave: Node2D) -> void:
	if cave.stage.has("gate"):
		var gate: Vector2 = cave.point("gate")
		_door(gate, GUIDE if cave.show_route and cave.goal == cave.room else ACTION)
		var title := "出古道"
		if cave.near_gate(): title = String(cave.view.keys.interact) + "  " + title
		_label(gate - Vector2(0, 108), title, ACTION)
	for dir: Vector2i in cave.portals:
		var edge: Dictionary = cave.portals[dir]
		var p: Vector2 = cave.exit_at(dir)
		var closed: bool = cave.locked(edge) or cave.sealed(edge)
		var color := GUIDE if cave.show_route and edge.key == cave.target else ACTION
		if closed:
			_door(p, DANGER if cave.locked(edge) else GUIDE, true)
			if dir.x:
				# Horizontal locked exits clamp soles 100 units from the edge.
				var stop: float = 100.0 if dir.x < 0 else cave.SIZE.x - 100.0
				draw_dashed_line(Vector2(stop, 75), Vector2(stop, cave.SIZE.y), Color(DANGER, 0.4), 1.5, 10)
		elif dir.x:
			_door(p, color)
		else:
			draw_line(p - Vector2(36, 0), p + Vector2(36, 0), color, 5.0)
		if not closed:
			_chevron(p - Vector2(0, 37 if dir.x else 17), Vector2(dir), 11, color)
	if cave.gate_time > 0.0:
		var t: float = cave.gate_time / 0.65
		draw_circle(cave.gate_flash, 20.0 + 76.0 * (1.0 - t), Color(GUIDE, t), false, 3, true)

# The arrow origin, cursor and release vector are the ones used for this shot.
# Invert its analytic trajectory for the short tail rather than extrapolating
# a straight streak or retaining a second projectile simulation.
func _arrow(p: Vector2, v: Vector2, gravity: float, age: float, bow: Node2D) -> void:
	if v.is_zero_approx(): return
	var history := minf(maxf(age, 0.0), 145.0 / v.length())
	var last := p
	for i in range(1, 8):
		var at: Vector2 = p + bow.projected(v, gravity, -history * i / 7.0)
		draw_line(last, at, Color(GUIDE, 0.5 - 0.06 * i), 2.0, true)
		last = at
	var axis := v.normalized()
	var tail := p - axis * 37
	draw_line(tail, p, INK, 5, true)
	draw_line(tail, p, CHALK, 2.4, true)
	_chevron(p, axis, 6, GUIDE)
	_chevron(tail + axis * 4, axis, 4, GUIDE)

func _prediction(bow: Node2D) -> void:
	if not bow.drawing: return
	draw_set_transform_matrix(get_global_transform_with_canvas().affine_inverse() * bow.get_global_transform_with_canvas())
	var start: Vector2 = bow.muzzle()
	var velocity: Vector2 = bow.aim * bow.speed(bow.charge)
	var gravity: float = bow.gravity(bow.charge)
	var color := GUIDE if bow.charge >= 0.999 else CHALK
	for i in range(1, 15):
		var p: Vector2 = start + bow.projected(velocity, gravity, i * 28.0 / velocity.length())
		draw_circle(p, 3.2, Color(INK, 0.8), true, -1, true)
		draw_circle(p, 1.95, Color(color, 1.0 - i * 0.042), true, -1, true)
	var cursor: Vector2 = bow.cursor if bow.cursor.is_finite() else bow.origin + bow.aim * 70.0
	draw_circle(cursor, 12, INK, false, 5, true)
	draw_arc(cursor, 12, -PI / 2, -PI / 2 + maxf(bow.charge, 0.001) * TAU, 46, color, 2.7, true)
	for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		draw_line(cursor + axis * 6, cursor + axis * 16, color, 1.8, true)
	draw_circle(cursor, 1.5, color)
	draw_set_transform_matrix(_space)

# Authored half-cycles, mirrored by exchanging near/far limbs after eight poses.
# Each row stores the two ankle offsets, hip height, torso lean and arm swing.
# The actor's travel phase and action clocks own all animation timing.
const WALK := [
	[15,-2, -14,-3, 29,3,-15], [11,-2, -16,-6, 27,4,-14],
	[7,-2, -14,-11, 28,4,-10], [3,-2, -8,-13, 30,3,-5],
	[-1,-2, 1,-12, 31,3,1], [-5,-2, 8,-10, 31,3,6],
	[-9,-2, 14,-7, 31,3,11], [-12,-2, 17,-4, 30,3,14],
]
const RUN := [
	[19,-2, -24,-12, 27,8,-21], [12,-2, -25,-17, 25,9,-19],
	[4,-2, -23,-24, 26,10,-12], [-4,-2, -16,-28, 28,10,-4],
	[-12,-2, -5,-23, 29,9,5], [-19,-4, 7,-20, 31,8,14],
	[-24,-7, 16,-14, 32,7,21], [-26,-10, 20,-7, 30,7,23],
]
# Push-off, travelling apex, reach, landing and weight recovery.
const LEAP := [
	[10,-2,-14,-4,26,9], [12,-6,-16,-3,28,9], [12,-11,-18,-3,31,9],
	[15,-18,-23,-6,31,10], [14,-24,-26,-12,32,10], [14,-24,-26,-17,32,9],
	[17,-21,-24,-21,32,7], [20,-16,-22,-20,31,5], [21,-11,-20,-16,30,3],
	[18,-7,-18,-12,30,2], [14,-3,-15,-8,30,3], [14,-2,-13,-3,26,6],
	[13,-2,-12,-2,22,10], [12,-2,-11,-2,24,9], [11,-2,-10,-2,27,6], [10,-2,-9,-2,29,3],
]

class Pose:
	var hip := Vector2(0, -30)
	var shoulder := Vector2(2, -48)
	var front_foot := Vector2(10, -2)
	var back_foot := Vector2(-10, -2)
	var front_hand := Vector2(13, -28)
	var back_hand := Vector2(-10, -29)
	var front_bend := 1.0
	var back_bend := 1.0
	var hurt := false
	var blade := 0.0
	var heavy := false
	var edge := 0.0
	var sweep := 0.0
	var bow := Vector2.ZERO
	var string := Vector2.ZERO
	var release := false

func _stride(pose: Pose, rig: Node2D, velocity: Vector2, grounded: bool, face: int, dash: bool, walk: bool) -> void:
	var state: StringName = rig.motion_state
	var phase: float = rig.locomotion_phase
	var frame := floori(phase * 16.0) % 16
	if dash:
		pose.hip = Vector2(-5, -25)
		pose.shoulder = Vector2(11, -36)
		pose.front_foot = Vector2(14, -4)
		pose.back_foot = Vector2(-30, -8)
		pose.front_hand = Vector2(34, -40)
		pose.back_hand = Vector2(-14, -31)
		return
	if state == &"wall":
		pose.hip.x = -5
		pose.shoulder = Vector2(-4, -46)
		pose.front_hand = Vector2(14, -62)
		pose.back_hand = Vector2(14, -37)
		pose.front_foot = Vector2(14, -17)
		pose.back_foot = Vector2(-8, -2)
		return
	if not grounded or state == &"land":
		var index := 12 if grounded else clampi(roundi(remap(velocity.y, -636, 580, 2, 10)), 2, 10)
		if rig.sprite.animation == &"jump": index = clampi(rig.sprite.frame, 2, 15)
		var row: Array = LEAP[index]
		var travel := -1.0 if velocity.x * face < -20 else 1.0
		pose.front_foot = Vector2(row[0] * travel, row[1])
		pose.back_foot = Vector2(row[2] * travel, row[3])
		pose.hip = Vector2(-2 * travel, -row[4])
		pose.shoulder = pose.hip + Vector2(row[5] * travel, -17)
		var lift := smoothstep(2, 8, index) - smoothstep(9, 13, index)
		pose.front_hand = pose.shoulder + Vector2(-23 * travel, 9 - lift * 17)
		pose.back_hand = pose.shoulder + Vector2((23 - lift * 3) * travel, -12 + lift * 26)
		pose.back_bend = travel
		return
	if state == &"crawl":
		var step := 9.0 * cos(TAU * phase)
		pose.hip = Vector2(-6, -15)
		pose.shoulder = Vector2(12, -21)
		pose.front_foot = Vector2(-10 + step, -3)
		pose.back_foot = Vector2(-17 - step, -3)
		pose.front_hand = Vector2(20 - step, -3)
		pose.back_hand = Vector2(21 + step, -3)
		return
	if state != &"run" and state != &"walk":
		var breathe := sin(float(rig._time) * 3.0)
		pose.shoulder.y += breathe
		pose.front_hand.x += breathe
		return
	var running := state == &"run" and not walk
	var row: Array = RUN[frame % 8] if running else WALK[frame % 8]
	var a := Vector2(row[0], row[1])
	var b := Vector2(row[2], row[3])
	pose.front_foot = a if frame < 8 else b
	pose.back_foot = b if frame < 8 else a
	pose.hip.y = -row[4]
	pose.shoulder = pose.hip + Vector2(row[5], -17 if running else -18)
	var swing: float = row[6] * (1 if frame < 8 else -1)
	var low := 21.0 - 0.025 * swing * swing
	if running:
		pose.front_hand = pose.shoulder + Vector2(4 + 0.84 * swing, 10 - swing * 0.55)
		pose.back_hand = pose.shoulder + Vector2(4 - 0.84 * swing, 10 + swing * 0.55)
	else:
		pose.front_hand = pose.shoulder + Vector2(2 + swing, low)
		pose.back_hand = pose.shoulder + Vector2(-2 - swing, low)
	if velocity.x * face < 0:
		pose.front_foot.x *= -1
		pose.back_foot.x *= -1
		pose.shoulder.x *= -1

func _hero(player: CharacterBody2D, cave: Node2D, room: Node2D) -> void:
	var actor: Object = cave.motor if cave else player
	var rig: Node2D = cave.hero if cave else player.hero_rig
	var bow: Node2D = cave.archery if cave else player.archery
	var feet: Vector2 = actor.pos if cave else player.global_position
	var grounded: bool = actor.floor_id >= 0 if cave else player.is_on_floor()
	var dash: bool = actor.dash > 0.0 if cave else player._dash_left > 0.0
	var scale_factor := 85.0 / 72.0 if cave else 1.0
	var face: int = actor.facing
	var weapon: Node2D = null if cave else player.weapons_v2
	var swinging: bool = actor.swing > 0.0 if cave else player._sword_flash > 0.0
	var chopping: bool = actor.heavy > 0.0 if cave else weapon.phase != "idle" and weapon.selected == "axe"
	var shooting: bool = bow.drawing or bow.release_time > 0.0
	if not cave:
		if chopping: face = weapon.swing_direction
		elif swinging and not shooting: face = player._sword_direction
		elif player._wall_direction != 0 and not shooting: face = player._wall_direction
	var protected_time: float = cave.invulnerable if cave else (room.invulnerability if room else 0.0)
	if grounded:
		draw_line(feet - Vector2(16, 0), feet + Vector2(16, 0), INK, 5.0, true)
	if protected_time > 0.0:
		draw_arc(feet - Vector2(0, 36 * scale_factor), 42 * scale_factor, -PI / 2,
			-PI / 2 + TAU * minf(1.0, protected_time / (1.55 if cave else 0.9)), 42, Color(ACTION, 0.68), 2.0, true)
	var pose := Pose.new()
	# On the surface a single key already exceeds the sprite rig's run threshold.
	# Distinguish ordinary walking from the double-tap run and held sprint.
	var walk: bool = not cave and not player._run_latched and absf(player.velocity.x) <= player.WALK_SPEED
	_stride(pose, rig, actor.velocity, grounded, face, dash, walk)
	var local := Transform2D(Vector2.RIGHT * face * scale_factor, Vector2.DOWN * scale_factor, feet)
	draw_set_transform_matrix(_space * local)
	if rig._action == &"hurt" or (room and protected_time > 0.59):
		var elapsed: float = rig._action_time if rig._action == &"hurt" else 0.9 - protected_time
		_recoil(pose, elapsed)
	elif cave and actor.tether >= 0:
		var hook: Vector2 = local.affine_inverse() * (actor.target - Vector2(0, 52))
		pose.front_hand = pose.shoulder + pose.shoulder.direction_to(hook) * 25
		pose.back_hand = pose.shoulder + pose.shoulder.direction_to(hook) * 14
		draw_line(pose.front_hand, hook, ACTION, 2.5, true)
	elif chopping:
		var t: float = 1.0 - actor.heavy / 0.52 if cave else weapon._elapsed / 0.88
		_swing(pose, t, true, 1, grounded)
	elif shooting:
		_draw_bow_pose(pose, bow, face, scale_factor)
	elif swinging:
		var t: float = 1.0 - actor.swing / 0.36 if cave else 1.0 - player._sword_flash / player.SWORD_FLASH_SECONDS
		_swing(pose, t, false, 1 if cave else player.sword_combo_step, grounded)
	elif cave and actor.plunge and not grounded:
		pose.front_hand = pose.shoulder + Vector2(25, -5)
		pose.back_hand = pose.shoulder + Vector2(-25, -5)
	_paint_pose(pose)
	draw_set_transform_matrix(_space)

func _recoil(pose: Pose, elapsed: float) -> void:
	var i := clampi(floori(elapsed * 20.0), 0, 6)
	var recoil: float = [0.58, 1.0, 0.94, 0.78, 0.52, 0.28, 0.12][i]
	pose.hurt = true
	pose.hip += Vector2(-5, 6) * recoil
	pose.shoulder = pose.hip + Vector2(2 - 15 * recoil, -18 + 4 * recoil)
	pose.front_hand = pose.shoulder + Vector2(19, 15 - 29 * recoil)
	pose.back_hand = pose.shoulder + Vector2(-14, 14 - 24 * recoil)
	pose.front_foot += Vector2(6, -7) * recoil
	pose.back_foot.x -= 3 * recoil
	pose.back_bend = -1.0
	for offset in [-0.7, 0.0, 0.7]:
		var ray := Vector2.RIGHT.rotated(offset)
		draw_line(pose.shoulder + ray * 25, pose.shoulder + ray * (25 + recoil * 17), DANGER, 2.6, true)

func _swing(pose: Pose, t: float, heavy: bool, combo: int, grounded: bool) -> void:
	var index := clampi(floori(t * 10.0), 0, 9)
	var angles := [-1.28, -1.08, -0.78, -0.43, -0.12, 0.20, 0.46, 0.73, 0.88, 0.68]
	if heavy:
		angles = [-1.52, -1.85, -2.1, -1.80, -0.74, 0.24, 0.43, 0.43, 0.29, -0.2]
	var reverse := -1.0 if combo == 2 else 1.0
	pose.edge = angles[index] * reverse
	pose.sweep = angles[maxi(0, index - 3)] * reverse
	pose.heavy = heavy
	pose.blade = 68.0 if heavy else (78.0 if combo == 3 else 57.0)
	var drive := smoothstep(0.12, 0.56, t)
	if grounded:
		pose.front_foot = Vector2(17, -2)
		pose.back_foot = Vector2(-16, -2)
		pose.hip = Vector2(-4 + 9 * drive, -28 + 5 * drive)
	pose.shoulder = pose.hip + Vector2(-3 + 12 * drive, -17)
	if grounded:
		var clearance := -pose.shoulder.y - (22.0 if heavy else 6.0)
		var limit := asin(clampf(clearance / (19.0 + pose.blade), 0.0, 1.0))
		pose.edge = minf(pose.edge, limit)
		pose.sweep = minf(pose.sweep, limit)
	var aim := Vector2.from_angle(pose.edge)
	pose.front_hand = pose.shoulder + Vector2(6, 4) + aim * 19.0
	pose.back_hand = pose.front_hand - aim * 9.0 if heavy else pose.shoulder + Vector2(-18, 12 - 15 * drive)
	pose.back_bend = -1.0
	if absf(pose.sweep - pose.edge) > 0.01:
		var trail := pose.blade + 16.0
		draw_arc(pose.shoulder + Vector2(6, 4), trail, pose.sweep, pose.edge, 24, Color(GUIDE, 0.48), 4, true)

func _draw_bow_pose(pose: Pose, bow: Node2D, face: int, factor: float) -> void:
	var axis: Vector2 = bow.aim * Vector2(face, 1)
	var grip: Vector2 = bow.muzzle() * Vector2(face, 1) / factor
	var q := clampf(bow.charge, 0.0, 1.0)
	var release: bool = not bow.drawing
	var high := smoothstep(0.35, 1.0, -axis.y)
	var low := smoothstep(0.35, 1.0, axis.y)
	pose.bow = axis
	pose.front_hand = grip
	pose.shoulder = Vector2(-2 + 3 * q - 11 * high - 9 * low, -44 - 2 * q + 9 * high + 5 * low)
	pose.front_bend = 1.0 if axis.y < -0.1 else -1.0
	pose.back_bend = -1.0 if axis.y > 0.4 else 1.0
	pose.release = release
	var pull := 36.0 - 11.0 * high
	if release:
		var t := clampf(1.0 - bow.release_time / 0.14, 0.0, 1.0)
		pose.back_hand = grip - axis * (pull + sin(PI * t) * 7.0) + Vector2(0, t * 10.0)
		pose.string = grip - axis * (9.0 + 6.0 * cos(PI * 3 * t) * (1.0 - t))
	else:
		pose.back_hand = grip - axis * lerpf(12.0, pull, q)
		pose.string = pose.back_hand

func _limb(root: Vector2, tip: Vector2, bone: float, bend: float, color: Color, leg: bool) -> void:
	# Two equal segments meet at a computed joint. A small minimum bend keeps
	# elbows and knees legible even on a fully extended contact frame.
	var axis := tip - root
	var offset := sqrt(maxf(4, bone * bone - axis.length_squared() * 0.25))
	var joint := (root + tip) * 0.5 + Vector2(-axis.y, axis.x).normalized() * offset * bend
	var points := PackedVector2Array([root, joint, tip])
	var width := 4.2 if leg else 3.6
	if leg:
		points.append(tip + Vector2(5.5, 0))
	draw_polyline(points, INK, width + 2.6, true)
	draw_polyline(points, color, width, true)
	draw_circle(joint, width * 0.67, color, true, -1, true)
	if not leg: draw_circle(tip, 3.2, color, true, -1, true)

func _paint_pose(pose: Pose) -> void:
	var near := DANGER if pose.hurt else CHALK
	var far := Color("cf8c87") if pose.hurt else FAR
	var shoulder := pose.shoulder
	var hip := pose.hip
	var head := shoulder + Vector2(clampf((shoulder.x - hip.x) * 0.47, -6, 7), -13.5)
	_limb(hip, pose.back_foot, 17.4, -1, far, true)
	_limb(shoulder, pose.back_hand, 13.7, pose.back_bend, far, false)
	draw_line(hip, shoulder, INK, 9, true)
	draw_line(hip, head, near, 5.2, true)
	_limb(hip, pose.front_foot, 17.4, -1, near, true)
	draw_circle(hip, 3.6, near, true, -1, true)
	# Keep the face readable when the grip crosses the vertical aim axis.
	if pose.blade > 0:
		_weapon(pose)
	if not pose.bow.is_zero_approx():
		_bow(pose)
	draw_circle(head, 10.5, INK, true, -1, true)
	draw_circle(head, 9.0, near, true, -1, true)
	draw_line(head + Vector2(3, -1), head + Vector2(8, -1), INK, 2.5, true)
	if pose.hurt:
		draw_line(head + Vector2(1, -4), head + Vector2(6, 2), INK, 1.7, true)
	_limb(shoulder, pose.front_hand, 13.7, pose.front_bend, near, false)
	draw_circle(shoulder, 3.3, near, true, -1, true)

func _weapon(pose: Pose) -> void:
	var axis := Vector2.from_angle(pose.edge)
	var n := axis.orthogonal()
	var grip := pose.front_hand
	var tip := grip + axis * pose.blade
	draw_line(grip - axis * 12.0, tip, INK, 6.5, true)
	draw_line(grip - axis * 12.0, tip, GUIDE, 3.7, true)
	if pose.heavy:
		draw_colored_polygon(PackedVector2Array([tip - axis * 16 - n * 6, tip + n * 14,
			tip + axis * 8 + n * 11, tip + axis * 7 - n * 16, tip - axis * 21 - n * 20]), CHALK)
	else:
		var guard := grip + axis * 6
		draw_line(guard - n * 8, guard + n * 8, GUIDE, 3.0, true)
		draw_line(guard, tip, CHALK, 3.0, true)

func _bow(pose: Pose) -> void:
	var axis := pose.bow
	var grip := pose.front_hand
	var top := grip - axis * 10 + axis.orthogonal() * 27
	var bottom := grip - axis * 10 - axis.orthogonal() * 27
	var curve := PackedVector2Array()
	for i in 17:
		var t := i / 16.0
		curve.append(top.lerp(bottom, t) + axis * (40.0 * t * (1.0 - t)))
	draw_polyline(curve, GUIDE, 3.6, true)
	draw_polyline(PackedVector2Array([top, pose.string, bottom]), EDGE, 1.6, true)
	if not pose.release:
		draw_line(pose.string, grip + axis * 10, CHALK, 2, true)
		_chevron(grip + axis * 10, axis, 4, CHALK)

