extends "res://animation/weapon_bow/layer_player.gd"
## Child of Player, in world units. H04 must align the hands to this grip contract.
const FLIGHT_LAYER := preload("res://animation/weapon_bow/layer_player.gd")
const WUP := 72.0 / 410.0
# The first three release frames finish the snap. The remaining source poses
# are the existing prepare frames, reused for re-nocking between held shots.
const RELEASE_SNAP_SECONDS := 0.070
const RENOCK_RATE := 3.0
var _available := false
var _was_aiming := false
var _shot_direction := -1
var _held_arrow: Sprite2D
var _previous_nock := Vector2.ZERO
var _previous_nock_direction := 0
var _release_nock := Vector2.ZERO
var _pending_flight_handoff := false

func _ready() -> void:
	_available = configure("res://assets/weapon_bow/runtime.json")
	if _available:
		_held_arrow = Sprite2D.new()
		_held_arrow.centered = false
		_held_arrow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_held_arrow.texture = _textures[_root + String(_clips.arrow_flight.frames[0].file)]
		_held_arrow.visible = false
		add_child(_held_arrow)
		var player := get_parent()
		if player.has_signal("bullet_fired"):
			# The adapter registers its release callback during Player._ready().
			player.ready.connect(func(): player.connect("bullet_fired", _on_bullet_visual), CONNECT_ONE_SHOT)

func _on_frame_sampled(frame: Dictionary) -> void:
	if not is_instance_valid(_held_arrow):
		return
	_held_arrow.visible = bool(frame.get("nocked_arrow", false))
	if _held_arrow.visible:
		var tail: Array = _clips.arrow_flight.frames[0].shaft_tail_socket_px
		_held_arrow.position = _string_nock(frame) - Vector2(float(tail[0]), float(tail[1]))

func _string_nock(frame: Dictionary) -> Vector2:
	var nock: Array = frame.string_nock_px
	var origin: Array = frame.origin_px
	return Vector2(float(nock[0]), float(nock[1])) - Vector2(float(origin[0]), float(origin[1]))

func advance_bow(delta: float, direction: int, aiming: bool) -> void:
	if not _available:
		return
	# The adapter advances before Player moves and emits bullet_fired. Preserve
	# the last displayed nock, not a prepare pose sampled on the shot tick.
	_previous_nock_direction = 0
	if aiming and visible and _held_arrow.visible:
		_previous_nock = _string_nock(_selected_frame)
		_previous_nock_direction = int(-signf(scale.x))
	if aiming and not _was_aiming and current_action() != "bow_release":
		play("bow_prepare")
	advance(delta * (RENOCK_RATE if current_action() == "bow_prepare" else 1.0))
	if aiming and current_action() == "bow_release" and _time >= RELEASE_SNAP_SECONDS:
		var elapsed := _time - RELEASE_SNAP_SECONDS
		play("bow_prepare")
		advance(elapsed * RENOCK_RATE)
	if is_finished():
		if aiming:
			play("bow_hold")
		else:
			reset_visual()
	elif not aiming and current_action() != "bow_release":
		reset_visual()
	if not aiming:
		_held_arrow.hide()
	_was_aiming = aiming
	sync_direction(direction)
	if visible:
		queue_redraw()

func sync_direction(direction: int) -> void:
	if current_action() == "bow_release":
		direction = _shot_direction
	position = Vector2(float(direction) * 27.0, -36.0)
	scale = Vector2(-float(direction) * WUP, WUP)

func _draw() -> void:
	if current_action() in ["bow_prepare", "bow_hold"] and int(_selected_frame.get("index", -1)) == 2:
		draw_circle(Vector2(-65, 0), 5.0, Color(0.96, 0.87, 0.68, 0.75), true, -1.0, true)

func on_actual_shot(direction: int) -> void:
	_shot_direction = direction
	_was_aiming = true
	if _available:
		play("bow_release")
		sync_direction(direction)
		_release_nock = _previous_nock if _previous_nock_direction == direction else _string_nock(_selected_frame)
		_previous_nock_direction = 0
		_pending_flight_handoff = true
		queue_redraw()

func _on_bullet_visual(bullet: Node2D) -> void:
	if not _pending_flight_handoff:
		return
	_pending_flight_handoff = false
	if bullet.get("live_arrow"):return
	var flight := bullet.get("_w02_arrow") as FLIGHT_LAYER
	if is_instance_valid(flight):
		flight.align_arrow_tail_at_launch(to_global(_release_nock))

func clear_bow() -> void:
	_was_aiming = false
	_previous_nock_direction = 0
	_pending_flight_handoff = false
	reset_visual()
