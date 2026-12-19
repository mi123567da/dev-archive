extends Camera2D

const EXPLORATION_WORLD_WIDTH := 1164.0
# The visible world width stays what it was; the character reads larger inside it.
const CHARACTER_FRAME := 1.20
const RIDGE_WIDE_RATIO := 1.0 / 1.10
const LANTERN_MIN_RATIO := 0.65 / 1.10
const ZOOM_RESPONSE := 4.0

# Scale with the window so a native-resolution screen keeps the same framing
# while drawing the character larger than the previous 1280×720 letterbox.
static func exploration_zoom(viewport_width: float) -> float:
	return maxf(0.2, viewport_width / EXPLORATION_WORLD_WIDTH * CHARACTER_FRAME)

# Collision-map coordinates for the sunstone fork, stepping stones and return path.
const RIDGE_MIN := Vector2(990.0, 325.0)
const RIDGE_MAX := Vector2(1290.0, 470.0)
const RIDGE_FEATHER := Vector2(45.0, 30.0)

const LANTERN_ENTER := 0.32
const LANTERN_HOLD_UNTIL := 1.15 # The ribbon reaches the step at 0.56 s.
const LANTERN_RETURN := 0.38
const LANTERN_RANGE := 500.0
const FRAME_GUTTER := 24.0

@onready var _player := get_parent() as CharacterBody2D
@onready var _map := _player.get_parent() as Node2D
@onready var _lantern := _map.get_node_or_null("EastLantern/WindLantern") as Node2D
@onready var _step := _map.get_node_or_null("EastLantern/ReturnStep") as Node2D

var lantern_hud: Control

var _exploration_zoom := 0.0
var _cue_elapsed := -1.0
var _cue_blend := 0.0
var _cue_release := 0.0
var _cue_zoom := 0.0
var _cue_offset := Vector2.ZERO

func _ready() -> void:
	_exploration_zoom = zoom.x
	add_to_group(&"east_lantern_listeners")
	_map.visibility_changed.connect(_on_map_visibility_changed)

func on_east_lantern_lit(world_position: Vector2) -> void:
	# The group is tree-wide. Only frame a cue from this camera's own map.
	if _cue_elapsed >= 0.0 or not is_current() or not _map.is_visible_in_tree():
		return
	if not is_instance_valid(_lantern) or not is_instance_valid(_step) or not _step.visible:
		return
	if not world_position.is_equal_approx(_lantern.global_position) or _player.get("controls_frozen"):
		return
	if _map.get("active_region") != "mountain" or _map.get("trial_active") or not _player_near_lantern():
		return
	_cue_elapsed = 0.0

func update_ridge_zoom(delta: float, map_point: Vector2, on_mountain: bool) -> void:
	var base := exploration_zoom(get_viewport_rect().size.x)
	var target := base
	if on_mountain:
		var edge := (map_point - RIDGE_MIN).min(RIDGE_MAX - map_point)
		var ridge_weight := smoothstep(0.0, RIDGE_FEATHER.x, edge.x) * smoothstep(0.0, RIDGE_FEATHER.y, edge.y)
		# Give narrow views room for the landing on either side, even before takeoff.
		var narrow_weight := 1.0 - smoothstep(540.0, 960.0, get_viewport_rect().size.x)
		target = lerpf(base, base * RIDGE_WIDE_RATIO, ridge_weight * narrow_weight)
	# Keep the normal zoom response running underneath the temporary framing.
	_exploration_zoom = lerpf(_exploration_zoom, target, 1.0 - exp(-ZOOM_RESPONSE * delta))
	if is_equal_approx(_exploration_zoom, target):
		_exploration_zoom = target
	if _cue_elapsed < 0.0:
		_apply_zoom(_exploration_zoom)
		return
	if not on_mountain:
		cancel_lantern_framing()
		return
	_update_lantern_framing(delta)

func _update_lantern_framing(delta: float) -> void:
	_cue_elapsed += delta
	if _cue_elapsed < LANTERN_HOLD_UNTIL and _player_near_lantern() and _fit_lantern_frame():
		_cue_blend = smoothstep(0.0, LANTERN_ENTER, _cue_elapsed)
	else:
		_cue_elapsed = maxf(_cue_elapsed, LANTERN_HOLD_UNTIL)
		_cue_release += delta
	if _cue_release >= LANTERN_RETURN:
		cancel_lantern_framing()
		return
	var weight := _cue_blend * (1.0 - smoothstep(0.0, LANTERN_RETURN, _cue_release))
	_apply_zoom(lerpf(_exploration_zoom, _cue_zoom, weight))
	offset = _cue_offset * weight

func _fit_lantern_frame() -> bool:
	var view_size := get_viewport_rect().size
	# Leave room for the wrapped status rows above and the message/hints below.
	var safe := Rect2(Vector2(FRAME_GUTTER, 112.0), Vector2(view_size.x - 2.0 * FRAME_GUTTER, 0.0))
	if is_instance_valid(lantern_hud) and lantern_hud.is_visible_in_tree():
		safe.position.y = maxf(safe.position.y, lantern_hud.get_global_rect().end.y + 12.0)
	else:
		for label_name in [&"objective", &"shortcuts", &"progress"]:
			var label := _map.get(label_name) as Control
			if is_instance_valid(label) and label.is_visible_in_tree() and label.size.x > 1.0:
				safe.position.y = maxf(safe.position.y, label.get_global_rect().end.y + 12.0)
	var message := _map.get("message") as Control
	var safe_bottom := minf(view_size.y - FRAME_GUTTER, message.position.y - 16.0)
	safe.size.y = safe_bottom - safe.position.y
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return false

	var bounds := Rect2(_lantern.global_position - Vector2(55.0, 50.0), Vector2(110.0, 110.0))
	bounds = bounds.merge(Rect2(_step.global_position - Vector2(65.0, 12.0), Vector2(130.0, 34.0)))
	bounds = bounds.merge(Rect2(_player.global_position - Vector2(42.0, 85.0), Vector2(84.0, 91.0)))
	var fit_zoom := minf(_exploration_zoom, minf(safe.size.x / bounds.size.x, safe.size.y / bounds.size.y))
	if fit_zoom < exploration_zoom(get_viewport_rect().size.x) * LANTERN_MIN_RATIO:
		return false

	var half_view := view_size * 0.5
	var min_center := bounds.end - (safe.end - half_view) / fit_zoom
	var max_center := bounds.position - (safe.position - half_view) / fit_zoom
	# Prefer the nearest valid center to the ordinary smoothed follow camera.
	# Camera2D's offset is in world units and does not alter its follow smoothing.
	var follow_center := get_screen_center_position() - offset
	var half_world := half_view / fit_zoom
	var map_min := Vector2(limit_left, limit_top) + half_world
	var map_max := Vector2(limit_right, limit_bottom) - half_world
	min_center = min_center.max(map_min)
	max_center = max_center.min(map_max)
	if min_center.x > max_center.x + 0.01 or min_center.y > max_center.y + 0.01:
		return false
	_cue_zoom = fit_zoom
	_cue_offset = follow_center.clamp(min_center, max_center.max(min_center)) - follow_center
	return true

func _player_near_lantern() -> bool:
	return is_instance_valid(_step) and _step.visible and is_instance_valid(_lantern) and (
		_player.global_position.distance_squared_to(_lantern.get_parent().global_position) <= LANTERN_RANGE * LANTERN_RANGE)

func _apply_zoom(value: float) -> void:
	var next := Vector2.ONE * value
	if next != zoom:
		zoom = next

func cancel_lantern_framing() -> void:
	if _cue_elapsed < 0.0:
		return
	_cue_elapsed = -1.0
	_cue_blend = 0.0
	_cue_release = 0.0
	_cue_offset = Vector2.ZERO
	offset = Vector2.ZERO
	_apply_zoom(_exploration_zoom)

func _on_map_visibility_changed() -> void:
	if not _map.is_visible_in_tree():
		cancel_lantern_framing()

func reset_exploration_smoothing() -> void:
	_exploration_zoom = exploration_zoom(get_viewport_rect().size.x)
	cancel_lantern_framing()
	_apply_zoom(_exploration_zoom)
	reset_smoothing()
