extends Node2D
## Pure visual module. The caller supplies post-move physics state; no body mutation.
const VIDEO_ROOT := "res://assets/hero_seedance/"
const NEW_ROOT := "res://assets/hero_actions_v2/"
const MOON_RIM := preload("res://character/visual_v2/moon_rim.gdshader")
const WALK_SECONDS := 32.0 / 30.0
const RUN_SECONDS := 0.900
# In each portrait half-stride, 0 receives weight, 6 pushes off and 7
# carries the flight silhouette. The reference GIF gives one beat ~60 ms.
const RUN_HALF_STARTS := [0.0, 0.060, 0.120, 0.180, 0.240, 0.300, 0.345, 0.390]
const LAND_POSE_SECONDS := 1.0 / 30.0
const MOVING_LAND_SECONDS := 2.0 * LAND_POSE_SECONDS
const LAND_SECONDS := 0.135
const RISE_END_SPEED := -160.0
const FALL_START_SPEED := 120.0
const TIMING_EPSILON := 0.000001
static var shared_frames: SpriteFrames
static var manifest: Dictionary
static var extra: Dictionary
static var portrait: Dictionary
var sprite: AnimatedSprite2D
var motion_state: StringName = &"idle"
var _time := 0.0
var locomotion_phase := 0.0
var _ground_launch := false
var _was_grounded := true
var _grounded := true
var _vertical := 0.0
var _action: StringName = &""
var _action_time := 0.0
var _damage_source: Node

func _ready() -> void:
	if shared_frames == null:
		manifest = JSON.parse_string(FileAccess.get_file_as_string(VIDEO_ROOT + "manifest.json"))
		extra = JSON.parse_string(FileAccess.get_file_as_string(NEW_ROOT + "manifest.json"))
		portrait = JSON.parse_string(FileAccess.get_file_as_string(NEW_ROOT + "portrait_manifest.json"))
		shared_frames = SpriteFrames.new()
		shared_frames.remove_animation(&"default")
		for dataset in [manifest, extra]:
			for clip in dataset.clips:
				shared_frames.add_animation(clip)
				shared_frames.set_animation_loop(clip, bool(dataset.clips[clip].loop))
				for frame_data in portrait[clip]:
					shared_frames.add_frame(clip, load(NEW_ROOT + String(frame_data.file)))
	sprite = AnimatedSprite2D.new()
	sprite.name = "VideoFrames"
	sprite.sprite_frames = shared_frames
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var moon_material := ShaderMaterial.new()
	moon_material.shader = MOON_RIM
	sprite.material = moon_material
	add_child(sprite)
	reset_motion()
	var player := get_parent().get_parent() if get_parent() != null else null
	if player != null and player.has_signal("bullet_fired"):
		player.connect("bullet_fired", _on_bullet_fired)
	if player != null and player.has_signal("sword_swung"):
		player.connect("sword_swung", _on_sword_swung)

func bind_damage_source(source: Node) -> void:
	if is_instance_valid(_damage_source) and _damage_source.is_connected("player_damaged", _on_player_damaged):
		_damage_source.disconnect("player_damaged", _on_player_damaged)
	_damage_source = source
	if is_instance_valid(source) and source.has_signal("player_damaged"):
		source.connect("player_damaged", _on_player_damaged)

func _on_bullet_fired(_bullet: Node) -> void:
	# Bullet timing remains authoritative. Visual reacts to the existing event.
	play_action(&"shoot")

func _on_sword_swung(_hits: int) -> void:
	play_action(&"sword")

func _on_player_damaged(_health: int) -> void:
	play_action(&"hurt")

func play_action(action: StringName) -> bool:
	if not extra.clips.has(String(action)) or action == &"wall":
		return false
	if bool(extra.clips[String(action)].grounded_only) and (not _grounded or motion_state == &"wall"):
		return false
	if _action == &"hurt" and action != &"hurt":
		return false
	# Repeated held-fire events must not keep the bow on its first frame.
	if _action == action:
		return false
	_action = action
	_action_time = 0.0
	_show_frame(action, 0, _grounded)
	return true

func update_motion(grounded: bool, horizontal: float, vertical: float, wall: bool, delta: float,
		gait: StringName = &"") -> void:
	delta = maxf(0.0, delta)
	if delta == 0.0:
		return
	_grounded = grounded
	var moving := absf(horizontal) > 5.0
	var state: StringName
	if grounded:
		var recovery := MOVING_LAND_SECONDS if moving else LAND_SECONDS
		if not _was_grounded or (motion_state == &"land" and _time + delta < recovery - TIMING_EPSILON):
			state = &"land"
		elif gait == &"sprint":
			state = &"run"
		elif gait == &"run":
			state = &"run"
		elif gait == &"walk":
			state = &"walk" if moving else &"idle"
		elif gait == &"crawl":
			state = &"crawl" if moving else &"idle"
		else:
			state = &"run" if absf(horizontal) > 260.0 else (&"walk" if moving else &"idle")
	elif wall:
		state = &"wall"
	elif vertical < RISE_END_SPEED:
		state = &"rise"
	elif vertical >= FALL_START_SPEED or motion_state in [&"fall", &"wall"] or (_was_grounded and vertical >= 0.0):
		state = &"fall"
	else:
		state = &"airborne"
	var restarted_jump := state == &"rise" and vertical < _vertical - 200.0
	var was_striding := motion_state in [&"walk", &"run"]
	var striding := state in [&"walk", &"run"]
	if state != motion_state or restarted_jump:
		if striding and not was_striding:
			# Resume on the closest receiving step, not in the middle of a swing.
			locomotion_phase = fmod(roundf(locomotion_phase * 2.0) * 0.5, 1.0) if motion_state == &"land" else 0.0
		_ground_launch = state == &"rise" and _was_grounded
		motion_state = state
		_time = 0.0
	else:
		_time += delta
	if striding and was_striding:
		var duration := RUN_SECONDS if state == &"run" else WALK_SECONDS
		locomotion_phase = fposmod(locomotion_phase + delta / duration, 1.0)
		if locomotion_phase > 1.0 - TIMING_EPSILON:
			locomotion_phase = 0.0
	if _action != &"":
		if wall or (_action != &"hurt" and not grounded):
			_action = &""
		else:
			_action_time += delta
			var durations: Array = extra.clips[String(_action)].durations_s
			var total := 0.0
			for duration in durations:
				total += float(duration)
			if _action_time >= total:
				_action = &""
	_vertical = vertical
	if _action != &"":
		_show_frame(_action, _timed_frame(extra.clips[String(_action)].durations_s, _action_time), grounded)
	else:
		_show_locomotion(grounded)
	_was_grounded = grounded

func _show_locomotion(grounded: bool) -> void:
	if motion_state == &"walk":
		_show_frame(&"walk", mini(15, floori(locomotion_phase * 16.0 + TIMING_EPSILON)), grounded)
	elif motion_state == &"run":
		var half := mini(1, floori(locomotion_phase * 2.0 + TIMING_EPSILON))
		var elapsed := (locomotion_phase * 2.0 - half) * RUN_SECONDS * 0.5
		var step := 0
		for i in range(1, RUN_HALF_STARTS.size()):
			if elapsed + TIMING_EPSILON < RUN_HALF_STARTS[i]:
				break
			step = i
		_show_frame(&"run", half * RUN_HALF_STARTS.size() + step, grounded)
	elif motion_state == &"crawl":
		# The crawl clip loops on its own timing; the floor line stays registered.
		_show_frame(&"crawl", mini(15, floori(locomotion_phase * 16.0 + TIMING_EPSILON)), grounded)
	elif motion_state == &"idle":
		var data: Dictionary = manifest.clips.idle
		# Play one settling cycle after motion, then hold the resting pose.
		var cycle := float(data.source_animation_duration_s)
		var times: Array = data.source_timepoints_s
		var sample_time: float = float(times[0]) + (_time if _time < cycle else 0.0)
		var selected := 0
		for i in times.size():
			if float(times[i]) <= sample_time:
				selected = i
		_show_frame(motion_state, selected, grounded)
	elif motion_state == &"wall":
		# Entry, held contact, slide; push-off is selected by subsequent physical rise.
		_show_frame(&"wall", 0 if _time < 0.06 else (1 if absf(_vertical) < 25.0 else 2), false)
	else:
		# Pose 2 is the last push-off, poses 11–12 are first contact and compression.
		# The pre-jump crouch belongs to the reference footage, not input latency.
		var pose: int
		match motion_state:
			&"rise":
				if _ground_launch and _time + TIMING_EPSILON < LAND_POSE_SECONDS:
					pose = 2
				else:
					pose = 3 if _vertical < -380.0 else 4
			&"airborne":
				var progress := inverse_lerp(RISE_END_SPEED, FALL_START_SPEED, _vertical)
				pose = 5 + clampi(floori(progress * 3.0), 0, 2)
			&"fall":
				var progress := inverse_lerp(FALL_START_SPEED, 520.0, _vertical)
				pose = 8 + clampi(floori(progress * 3.0), 0, 2)
			_:
				pose = 11 + mini(4, floori((_time + TIMING_EPSILON) / LAND_POSE_SECONDS))
		_show_frame(&"jump", pose, grounded)

func _show_frame(clip: StringName, index: int, grounded: bool) -> void:
	# One pose owns the silhouette and its authored alpha. Drawing two fading
	# poses leaks background through their overlap and leaves the old outline.
	sprite.animation = clip
	sprite.frame = index
	var origin: Array = extra.runtime_origin_px if extra.clips.has(String(clip)) else manifest.runtime_origin_px
	var bottom := float(portrait[String(clip)][index].bottom) if grounded else float(origin[1])
	sprite.position = -Vector2(float(origin[0]), bottom)

func uses_video_pose() -> bool:
	return portrait[String(sprite.animation)][sprite.frame].has("source_frame")

## Current pose's fist center in world coordinates, including facing and foot registration.
## Call after update_motion. The first hand carries bow, sword or axe; the second draws the bowstring.
func hand_socket_global(off_hand: bool = false) -> Vector2:
	var sockets: Array = portrait[String(sprite.animation)][sprite.frame].hands
	var point: Array = sockets[1 if off_hand else 0]
	return sprite.to_global(Vector2(float(point[0]), float(point[1])))

func _timed_frame(durations: Array, elapsed: float) -> int:
	for i in durations.size():
		elapsed -= float(durations[i])
		if elapsed < 0.0:
			return i
	return durations.size()-1

func pause_motion() -> void:
	# No process/tween runs outside update_motion, so pause retains exact phase.
	pass

func reset_motion() -> void:
	motion_state = &"idle"
	_time = 0.0
	locomotion_phase = 0.0
	_ground_launch = false
	_was_grounded = true
	_grounded = true
	_vertical = 0.0
	_action = &""
	_action_time = 0.0
	if is_instance_valid(sprite):
		_show_frame(&"idle", 0, true)
