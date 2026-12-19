extends Node2D
## Optional shortcut from the east bow terrace to the existing westbound trail.

signal lock_hit(world_position: Vector2)
signal bridge_settled(world_position: Vector2)

const STATE_KEY := "east_bow_bridge_open"
const TARGET_LAYER := 2
const TERRAIN_LAYER := 1
const DROP_SECONDS := 0.78
const RAISED_ANGLE := 0.53
const INK := Color("30251f")
const BRASS := Color("eac17a")
const GOLDEN_LOCK := preload("res://maps/trail_sample/trailcraft_2.png")
const MOORING := preload("res://maps/terrain_v2/field_art_3.png")
# Authored in the collision map's reference pixels. The left end overlaps
# repair_landing_026, and the right end rests on the bow terrace.
const DECK_POINTS := [Vector2(1585, 191.25), Vector2(1528, 191.25), Vector2(1458, 222)]
const LOCK_POINT := Vector2(1549, 186.2)

enum State { LOCKED, FALLING, OPEN }

class ArrowLock extends StaticBody2D:
	signal struck

	func hit() -> void:
		struck.emit()

class TimberDeck extends Node2D:
	const PINE := preload("res://maps/bow_bridge/pine.png")
	const HEMP := preload("res://maps/bow_bridge/hemp.png")
	var points: PackedVector2Array

	func _ready() -> void:
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	func _strip(a: Vector2, b: Vector2, height: float, texture: Texture2D, u: float, span: float) -> void:
		var down := Vector2(0, height)
		draw_colored_polygon(PackedVector2Array([a, b, b + down, a + down]), Color.WHITE,
			PackedVector2Array([Vector2(u, 0), Vector2(u + span, 0), Vector2(u + span, 1), Vector2(u, 1)]), texture)

	func _draw() -> void:
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			var count := ceili(a.distance_to(b) / 19.0)
			for j in count:
				var start := a.lerp(b, float(j) / count)
				var end := a.lerp(b, float(j + 1) / count)
				var bottom := Vector2(0, 12)
				_strip(start, end, bottom.y, PINE, fmod(j * 0.37, 1.0), 0.23)
				draw_line(start.lerp(end, 0.08), start.lerp(end, 0.78), Color("b8ab91"), 1.5, true)
				draw_line(end, end + bottom, INK, 1.5, true)
				if j % 5 == 0:
					var rivet := start.lerp(end, 0.35) + Vector2(0, 6)
					draw_circle(rivet, 3.0, Color("493b32"), true, -1, true)
					draw_arc(rivet, 2.2, 0.1, 2.5, 8, Color("718575"), 1.4, true)
					draw_circle(rivet - Vector2(0.6, 0.6), 1.0, Color("a27955"))
			var offset := Vector2(0, 11)
			_strip(a + offset, b + offset, 7, HEMP, 0.0, a.distance_to(b) / 48.0)

var _map: Node2D
var _lock: ArrowLock
var _sign: Label
var _bow_glint: Polygon2D
var _deck: StaticBody2D
var _timber: TimberDeck
var _state := State.LOCKED
var _elapsed := 0.0
var _post_foot := Vector2.ZERO

func configure(map: Node2D) -> void:
	_map = map
	name = "BowBridge"
	position = DECK_POINTS[0] * _map.map_scale
	z_index = 3
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_map.add_child(self)

	_lock = ArrowLock.new()
	_lock.name = "ChainLock"
	_lock.position = LOCK_POINT * _map.map_scale - position
	var base_x := position.x + _lock.position.x
	var support := preload("res://maps/painted_scene_props.gd").sample_support_surface(
		_map.map_data, "mountain", base_x, position.y)
	_post_foot = Vector2(_lock.position.x, float(support.get("y", position.y+23.0))-position.y)
	_lock.collision_layer = TARGET_LAYER
	_lock.collision_mask = 0
	var lock_shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(32, 32)
	lock_shape.shape = rectangle
	_lock.add_child(lock_shape)
	add_child(_lock)
	# bullet.gd dispatches hit() during the physics overlap callback.
	_lock.struck.connect(_release, CONNECT_DEFERRED)
	_sign = Label.new()
	_sign.text = "索桥金锁"
	# The raised timber passes above the plaque. Keep the type clear at fractional zoom.
	_sign.position = _lock.position + Vector2(-32, -76)
	_sign.scale = Vector2.ONE / 3.0
	_sign.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("142031ef")
	plate.set_corner_radius_all(12)
	plate.expand_margin_left = 12
	plate.expand_margin_right = 12
	_sign.add_theme_stylebox_override("normal", plate)
	_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sign.add_theme_font_size_override("font_size", 48)
	_sign.add_theme_color_override("font_color", BRASS)
	_sign.add_theme_color_override("font_outline_color", INK)
	_sign.add_theme_constant_override("outline_size", 3)
	add_child(_sign)

	_deck = StaticBody2D.new()
	_deck.name = "Deck"
	_deck.collision_mask = 0
	_deck.set_meta("region", "mountain")
	_deck.set_meta("kind", "bridge")
	_deck.set_meta("one_way", true)
	_deck.set_meta("wall_climbable", false)
	_deck.add_to_group("walkable_platforms")
	add_child(_deck)
	var points := PackedVector2Array()
	for point in DECK_POINTS:
		points.append(point * _map.map_scale - position)
	var polygon := points.duplicate()
	for i in range(points.size() - 1, -1, -1):
		polygon.append(points[i] + Vector2(0, 13))
	var deck_shape := CollisionPolygon2D.new()
	deck_shape.polygon = polygon
	deck_shape.one_way_collision = true
	_deck.add_child(deck_shape)

	_timber = TimberDeck.new()
	_timber.points = points
	add_child(_timber)

	# Only the unclaimed bow needs a beacon. Leave the checkpoint and atlas alone.
	_bow_glint = _map.get_node("Landmark_bow").get_child(0) as Polygon2D
	_bow_glint.scale = Vector2.ONE * 0.625
	_bow_glint.position.y = -38.0
	_map.campaign_changed.connect(_refresh_bow_glint)
	restore_campaign()

func _refresh_bow_glint() -> void:
	_bow_glint.visible = not _map.has_bow

func restore_campaign() -> void:
	_refresh_bow_glint()
	var saved: Variant = _map.world_state.get(STATE_KEY, false)
	_set_state(State.OPEN if _map.has_bow and saved is bool and saved else State.LOCKED)

func hint_at(player_position: Vector2) -> String:
	if not _map.has_bow or _map.active_region != "mountain":
		return ""
	var terrace: Vector2 = _map.landmark_position("bow")
	if player_position.distance_to(terrace) > 160.0:
		# A forward jump can land on the old road below the one-way deck.
		if player_position.x < _lock.global_position.x - 115.0 or player_position.x > terrace.x:
			return ""
		var floor_body = _map.standing_body()
		if floor_body == null or floor_body != _map.bodies.get("repair_flight_027"):
			return ""
		if _state == State.LOCKED:
			return "旧路向左下山 · 想走索桥，向右回弓台瞄准金锁"
		return "桥下旧路也能到对岸 · 向右回弓台上桥"
	if _state == State.LOCKED:
		return "可选索桥 · 站稳在弓台上，瞄准左侧金锁，按 %s 蓄满后松手" % _map.controls.prompt("shoot")
	if _state == State.FALLING:
		return "锁链已断，等木桥落稳"
	return "木桥已落稳 · 向左走上桥，接回山道"

func _release() -> void:
	if _state != State.LOCKED or not _map.has_bow or _map.active_region != "mountain" or _map.trial_active or _map.player.controls_frozen:
		return
	_set_state(State.FALLING)
	lock_hit.emit(_lock.global_position)

func _physics_process(delta: float) -> void:
	if _map.player.controls_frozen:
		return
	_elapsed += delta
	var progress := clampf(_elapsed / DROP_SECONDS, 0.0, 1.0)
	_timber.rotation = RAISED_ANGLE * (1.0 - progress * progress)
	if progress < 1.0:
		return
	_set_state(State.OPEN)
	_map.world_state[STATE_KEY] = true
	_map.campaign_changed.emit()
	bridge_settled.emit(to_global(_timber.points[-1]))

func _set_state(value: State) -> void:
	_state = value
	_elapsed = 0.0
	_lock.collision_layer = TARGET_LAYER if value == State.LOCKED else 0
	_sign.visible = value == State.LOCKED
	_deck.collision_layer = TERRAIN_LAYER if value == State.OPEN else 0
	_timber.rotation = 0.0 if value == State.OPEN else RAISED_ANGLE
	set_physics_process(value == State.FALLING)
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(_timber):
		return
	var pin := _lock.position
	var rim := BRASS if _state == State.LOCKED else Color("826d59")
	var post_top := pin + Vector2(0, -50)
	var pole_scale:=Vector2(.16, maxf(1.0, _post_foot.y-post_top.y+4.0)/627.0)
	draw_texture_rect(MOORING, Rect2(post_top-Vector2(309,20)*pole_scale,MOORING.get_size()*pole_scale),false,Color("dce3f2"))
	draw_circle(Vector2.ZERO, 10, INK)
	draw_circle(Vector2.ZERO, 5, BRASS)
	if _state == State.LOCKED:
		var tip := _timber.points[-1].rotated(_timber.rotation)
		var hook := pin + Vector2(0, -20)
		var count := maxi(1, ceili(hook.distance_to(tip) / 10.0))
		var axis := (tip-hook).normalized()
		draw_line(hook, tip, Color("2c2333"), 4, true)
		for i in count:
			var link := hook.lerp(tip, (i+.5) / count)
			var normal := axis.orthogonal() * (2.2 if i%2==0 else .9)
			draw_line(link-axis*4.9+normal,link+axis*4.9+normal,Color("cab697"),1.4,true)
			draw_line(link-axis*4.9-normal,link+axis*4.9-normal,Color("887661"),1.2,true)
			draw_line(link-axis*4.9-normal,link-axis*4.9+normal,Color("c2a271"),1.2,true)
		# The brass boss is centered on the unchanged 32 x 32 arrow target.
		var ratio:=.122
		draw_texture_rect(GOLDEN_LOCK,Rect2(pin-Vector2(383,284)*ratio,GOLDEN_LOCK.get_size()*ratio),false)
	elif _state == State.FALLING:
		draw_line(pin, pin + Vector2(-8, 24), rim, 3, true)
	if _state != State.LOCKED:
		draw_circle(pin,8,INK)
		draw_arc(pin,6,.7,TAU+.1,20,rim,2,true)
