extends Node2D
## Optional bow-side target and a return step between the two arms of the east trail.

const LANTERN_ART := preload("res://maps/east_lantern/lantern_art.gd")
const REWARD_FLOURISH := preload("res://maps/east_lantern/reward_flourish.gd")
const STATE_KEY := "east_lantern_lit"
const LISTENERS := &"east_lantern_listeners"
const ARROW_TARGET_LAYER := 2
# Offsets from the bow landmark on the 1119 trail. The step sits between
# repair_flight_027 above and repair_flight_026 below.
const LANTERN_OFFSET := Vector2(188, -36)
const STEP_OFFSET := Vector2(-375, 270)
const STEP_SIZE := Vector2(122, 14)
# In the rock face, below the carving and above a player standing on the step.
const GUIDE_OFFSET := STEP_OFFSET - Vector2(0, 118)
const LIT_NOTICE := "风灯已亮 · 弓台左侧的莲花石刻下有折返踏板"
const GOLD := Color("f5cf87")
const INK := Color("222c3c")

class ArrowTarget extends StaticBody2D:
	signal struck

	func hit() -> void:
		# Existing arrows call hit() while physics is flushing overlap events.
		struck.emit()

var _map: Node2D
var _lantern := Node2D.new()
var _art: Node2D
var _target: ArrowTarget
var _step: StaticBody2D
var _guide: Label
var _drop_keys := ""
var _prompt_shown := false
var _lit := false
var _paused := false
var _flourish: Node2D

func configure(map: Node2D, bow_position: Vector2) -> void:
	_map = map
	name = "EastLantern"
	position = bow_position
	z_index = 3
	map.add_child(self)
	_lantern.name = "WindLantern"
	_lantern.position = LANTERN_OFFSET
	add_child(_lantern)
	_art = LANTERN_ART.new()
	_art.name = "LanternArt"
	_art.scale = Vector2.ONE * 0.8
	_lantern.add_child(_art)
	_target = ArrowTarget.new()
	_target.name = "ArrowTarget"
	_target.collision_layer = ARROW_TARGET_LAYER
	_target.collision_mask = 0
	_add_shape(_target, Vector2(34, 44))
	_lantern.add_child(_target)
	_target.struck.connect(_ignite, CONNECT_DEFERRED)
	_build_return_step()
	_map.controls.bindings_changed.connect(_refresh_guide)
	_map.controls.device_changed.connect(_refresh_guide)
	_refresh_guide()

func set_paused(value: bool) -> void:
	_paused = value
	_art.set_paused(value)
	if is_instance_valid(_flourish) and not _flourish.is_queued_for_deletion():
		_flourish.set_paused(value)

func restore_campaign() -> void:
	if is_instance_valid(_flourish):
		_flourish.hide()
		_flourish.queue_free()
		_flourish = null
	_prompt_shown = false
	_set_lit(_saved_lit(), true)

func _saved_lit() -> bool:
	var saved: Variant = _map.world_state.get(STATE_KEY, false)
	return _map.has_bow and saved is bool and saved

func _process(_delta: float) -> void:
	var has_bow: bool = _map.has_bow
	var saved_lit := _saved_lit()
	if _lit != saved_lit:
		_set_lit(saved_lit, true)
	if not has_bow:
		_prompt_shown = false
	var player: CharacterBody2D = _map.player
	if not has_bow or _paused or _map.trial_active or not is_instance_valid(player) or player.controls_frozen:
		_guide.hide()
		return
	if _lit:
		_update_guide(player)
		return
	if not _prompt_shown and player.global_position.distance_to(global_position) <= 155.0:
		_prompt_shown = true
		_map._say("可选 · 站在弓台瞄准风灯，长按 %s 一秒后松手。" % _map.controls.prompt("shoot"))

func _refresh_guide(_device := "") -> void:
	_drop_keys = "%s＋%s" % [_map.controls.prompt("move_down"), _map.controls.prompt("jump")]

func _update_guide(player: CharacterBody2D) -> void:
	var dx := absf(player.global_position.x - _step.global_position.x)
	var hint := ""
	if dx <= 170.0 and player.is_on_floor():
		# The bridge and the lower trail also cross this column.
		var support: StaticBody2D = _map.standing_body()
		var still := is_zero_approx(player.velocity.x)
		if support == _step:
			if _map.message.visible and _map.message.text == LIT_NOTICE:
				_map._message_remaining = 0.0
			hint = _drop_keys + "  再下穿回山道" if still else "在踏板上停稳"
		elif support != null and support == _map.bodies.get("repair_flight_027"):
			var aligned := dx <= STEP_SIZE.x * 0.5 - 12.0
			hint = _drop_keys + "  下穿到踏板" if aligned and still else "折返 · 在莲花石刻前停稳"
	_guide.visible = not hint.is_empty()
	if _guide.visible and _guide.text != hint:
		_guide.text = hint
		_guide.reset_size()
		_guide.position = GUIDE_OFFSET - _guide.size * _guide.scale * 0.5

func _ignite() -> void:
	if _lit or _saved_lit() or _paused or get_tree().paused or not _map.has_bow or _map.trial_active:
		return
	if not is_instance_valid(_map.player) or _map.player.controls_frozen:
		return
	_map.world_state[STATE_KEY] = true
	_set_lit(true)
	_map._say(LIT_NOTICE)
	_flourish = REWARD_FLOURISH.new()
	add_child(_flourish)
	_flourish.reveal(_lantern.global_position, _step.global_position)
	get_tree().call_group(LISTENERS, &"on_east_lantern_lit", _lantern.global_position)
	_map.campaign_changed.emit()

func _set_lit(value: bool, instant := false) -> void:
	if _lit == value and not instant:
		return
	_lit = value
	_art.set_lit(value, instant)
	_target.collision_layer = 0 if value else ARROW_TARGET_LAYER
	_step.collision_layer = 1 if value else 0
	_step.visible = value
	_guide.hide()

func _build_return_step() -> void:
	_step = StaticBody2D.new()
	_step.name = "ReturnStep"
	_step.position = STEP_OFFSET
	_step.collision_layer = 0
	_step.collision_mask = 0
	_step.visible = false
	_step.add_to_group("walkable_platforms")
	_step.set_meta("region", "mountain")
	_step.set_meta("one_way", true)
	_step.set_meta("drop_through", true)
	_step.set_meta("platform_thickness", STEP_SIZE.y)
	var shape := _add_shape(_step, STEP_SIZE)
	shape.position.y = STEP_SIZE.y * 0.5
	shape.one_way_collision = true
	add_child(_step)

	var half_width := STEP_SIZE.x * 0.5
	var stone := Polygon2D.new()
	stone.polygon = PackedVector2Array([Vector2(-half_width, 0), Vector2(half_width, 0), Vector2(half_width - 9, 10), Vector2(15, 18), Vector2(-27, 15), Vector2(-half_width + 6, 8)])
	stone.color = INK
	stone.antialiased = true
	_step.add_child(stone)
	var edge := Line2D.new()
	edge.points = PackedVector2Array([Vector2(-half_width, 0), Vector2(half_width, 0)])
	edge.width = 3.0
	edge.default_color = GOLD
	edge.antialiased = true
	_step.add_child(edge)

	_guide = Label.new()
	_guide.name = "ReturnGuide"
	_guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide.scale = Vector2.ONE / 3.0
	_guide.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_guide.add_theme_font_size_override("font_size", 45)
	_guide.add_theme_color_override("font_color", Color("ffdfa4"))
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("0b1a2bf5")
	plate.border_color = GOLD
	plate.set_border_width_all(2)
	plate.set_corner_radius_all(12)
	plate.set_content_margin_all(9)
	plate.content_margin_left = 30
	plate.content_margin_right = 30
	_guide.add_theme_stylebox_override("normal", plate)
	_guide.hide()
	add_child(_guide)

func _add_shape(body: StaticBody2D, dimensions: Vector2) -> CollisionShape2D:
	var rectangle := RectangleShape2D.new()
	rectangle.size = dimensions
	var shape := CollisionShape2D.new()
	shape.shape = rectangle
	body.add_child(shape)
	return shape
