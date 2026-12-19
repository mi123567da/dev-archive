extends Node2D
## Pure visual module. The caller supplies post-move physics state; no body mutation.
const VIDEO_ROOT := "res://assets/hero_seedance/"
const NEW_ROOT := "res://assets/hero_actions_v2/"
const MOON_RIM := preload("res://character/visual_v2/moon_rim.gdshader")
const WALK_SECONDS := 32.0 / 30.0
const RUN_SECONDS := 0.900
const WALK_REFERENCE_SPEED: float = 195.0
const RUN_REFERENCE_SPEED: float = 390.0
const RUN_ENTER_SPEED: float = 272.0
const RUN_EXIT_SPEED: float = 248.0
const WALK_CYCLE_DISTANCE: float = WALK_SECONDS * WALK_REFERENCE_SPEED
const RUN_CYCLE_DISTANCE: float = RUN_SECONDS * RUN_REFERENCE_SPEED
const WORLD_SCALE := 72.0 / 410.0
const CRAWL_CYCLE_DISTANCE := 304.0 * WORLD_SCALE
# Original 304 px stride, registered on the 640 px uncut frames. Every
# interval exceeds a 60 Hz step at 150 world px/s.
const CRAWL_MARKS := [0,15,30,45,69,93,115,132,147,162,177,192,210,230,258,285]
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
var ink := preload("res://character/visual_v2/ink_pose.gd").new()
var traversal_motor: RefCounted
var motion_state: StringName = &"idle"
var _time := 0.0
var locomotion_phase := 0.0
var _run_weight: float = 0.0
var _ground_launch := false
var _wall_launch: bool = false
var _was_grounded := true
var _grounded := true
var _pose_grounded: bool = false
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
	ink.name = "PaintedPose"
	sprite.add_child(ink)
	ink.prepare(self)
	var sketch = preload("res://character/visual_v2/stride_study.gd").new()
	sketch.name = "StrideStudy"
	add_child(sketch)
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
	if motion_state == &"crawl" and action == &"sword":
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
		gait: StringName = &"", ground_travel: float = -1.0, wall_kick: bool = false) -> void:
	if delta <= 0.0:
		return
	_grounded = grounded
	var travel: float = ground_travel if ground_travel >= 0.0 else absf(horizontal) * delta
	var speed: float = travel / delta
	var moving: bool = speed > 5.0
	var pose_delta: float = delta
	var state: StringName
	if grounded:
		var recovery: float = MOVING_LAND_SECONDS if moving else LAND_SECONDS
		if motion_state == &"land" and speed > RUN_REFERENCE_SPEED and delta < LAND_POSE_SECONDS:
			pose_delta = minf(LAND_POSE_SECONDS, delta * speed / RUN_REFERENCE_SPEED)
		if gait == &"crawl":
			state = &"crawl"
		elif not _was_grounded or (motion_state == &"land" and _time + pose_delta < recovery - TIMING_EPSILON):
			state = &"land"
		elif not moving:
			state = &"idle"
		else:
			var threshold: float = RUN_EXIT_SPEED if motion_state == &"run" else RUN_ENTER_SPEED
			state = &"run" if speed >= threshold else &"walk"
	elif wall:
		state = &"wall"
	elif vertical < RISE_END_SPEED:
		state = &"rise"
	elif vertical >= FALL_START_SPEED or motion_state == &"fall" or motion_state == &"wall" or (_was_grounded and vertical >= 0.0):
		state = &"fall"
	else:
		state = &"airborne"
	var restarted_jump: bool = state == &"rise" and vertical < _vertical - 1.0
	ink.advance_painted_stride(state, motion_state, travel, delta, absf(horizontal))
	ink.track_line(traversal_motor,delta)
	_advance_stride(state, travel, speed)
	if state != motion_state or restarted_jump:
		_ground_launch = state == &"rise" and _was_grounded
		_wall_launch = state == &"rise" and wall_kick
		motion_state = state
		_time = 0.0
	else:
		_time += pose_delta
	if _action != &"":
		var cave_attack: bool = traversal_motor != null and (traversal_motor.swing > 0.0 or traversal_motor.heavy > 0.0)
		if cave_attack or wall or (_action != &"hurt" and not grounded) or (state == &"crawl" and _action == &"sword"):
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
	ink.update(delta)
	_was_grounded = grounded

func _advance_stride(state: StringName, travel: float, speed: float) -> void:
	if state == &"crawl":
		if motion_state != &"crawl":
			locomotion_phase = 0.0
		if travel > 0.0:
			locomotion_phase = fposmod(locomotion_phase + travel / CRAWL_CYCLE_DISTANCE, 1.0)
	elif state == &"walk" or state == &"run":
		_run_weight = clampf(inverse_lerp(WALK_REFERENCE_SPEED, RUN_REFERENCE_SPEED, speed), 0.0, 1.0)
		if motion_state == &"walk" or motion_state == &"run":
			var cycle_distance: float = lerpf(WALK_CYCLE_DISTANCE, RUN_CYCLE_DISTANCE, _run_weight)
			locomotion_phase = fposmod(locomotion_phase + travel / cycle_distance, 1.0)
		elif motion_state == &"land":
			locomotion_phase = fmod(roundf(locomotion_phase * 2.0) * 0.5, 1.0)
		else:
			locomotion_phase = 0.0
	elif state == &"idle" or motion_state == &"crawl":
		locomotion_phase = 0.0
	if locomotion_phase > 1.0 - TIMING_EPSILON:
		locomotion_phase = 0.0

func _stride_frame() -> int:
	var half: int = mini(1, floori(locomotion_phase * 2.0 + TIMING_EPSILON))
	var elapsed: float = (locomotion_phase * 2.0 - half) * RUN_SECONDS * 0.5
	var step: int = 0
	for index in range(1, RUN_HALF_STARTS.size()):
		var start: float = lerpf(index * RUN_SECONDS / 16.0, float(RUN_HALF_STARTS[index]), _run_weight)
		if elapsed + TIMING_EPSILON < start:
			break
		step = index
	var target: int = half * RUN_HALF_STARTS.size() + step
	if sprite.animation == &"walk" or sprite.animation == &"run":
		var advance: int = posmod(target - sprite.frame, 16)
		if advance == 15:
			return sprite.frame
		# At 820 px/s the art needs 37.4 poses/s. A one-pose cap at 30 Hz
		# eventually snaps eight poses ahead. Shed one in-between pose when
		# behind, never skip the weight-bearing contacts (0 and 8).
		if advance >= 3 and advance < 8 and (sprite.frame + 1) % 8 != 0:
			return (sprite.frame + 2) % 16
		if advance > 1 and advance < 8:
			return (sprite.frame + 1) % 16
	return target

# The cave motor also allows a strike during a jump. Drive its poses from
# the hit window so a landing cannot restart the wind-up.
func _traversal_pose(swing: float, heavy: float, tethered: bool, dashing: bool, gliding: bool) -> bool:
	if heavy > 0.0 and not ink.carry_arc:
		_show_frame(&"axe", _timed_frame(extra.clips.axe.durations_s, 0.52 - heavy), _grounded)
	elif swing > 0.0 and not ink.carry_arc:
		_show_frame(&"sword", _timed_frame(extra.clips.sword.durations_s, 0.36 - swing), _grounded)
	elif tethered:
		_show_frame(&"shoot", 1, false)
	elif dashing:
		_show_frame(&"run", 3, _grounded)
	elif gliding and not _grounded:
		_show_frame(&"jump", 8, false)
	else:
		return false
	return true

func _show_locomotion(grounded: bool) -> void:
	if traversal_motor != null:
		var m := traversal_motor
		if _traversal_pose(m.swing, m.heavy, m.tether >= 0, m.dash > 0.0, m.plunge): return
	if motion_state == &"walk" or motion_state == &"run":
		_show_frame(motion_state, _stride_frame(), grounded)
	elif motion_state == &"crawl":
		var distance := locomotion_phase * 304.0 + TIMING_EPSILON
		var frame := CRAWL_MARKS.bsearch(distance, false) - 1
		_show_frame(&"crawl", frame, grounded)
	elif motion_state == &"idle":
		var data: Dictionary = manifest.clips.idle
		var cycle: float = float(data.source_animation_duration_s)
		var times: Array = data.source_timepoints_s
		var sample_time: float = float(times[0]) + fposmod(_time, cycle) + TIMING_EPSILON
		var selected: int = 0
		for index in range(1, times.size()):
			if float(times[index]) > sample_time:
				break
			selected = index
		_show_frame(motion_state, selected, grounded)
	elif motion_state == &"wall":
		var entry: float = float(extra.clips.wall.durations_s[0])
		_show_frame(&"wall", 0 if _time < entry else (1 if absf(_vertical) < 25.0 else 2), false)
	elif _wall_launch and _time < float(extra.clips.wall.durations_s[3]):
		_show_frame(&"wall", 3, false)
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
	if sprite.animation == clip and sprite.frame == index and _pose_grounded == grounded:
		return
	_pose_grounded = grounded
	sprite.animation = clip
	sprite.frame = index
	var origin: Array = extra.runtime_origin_px if extra.clips.has(String(clip)) else manifest.runtime_origin_px
	var bottom := float(portrait[String(clip)][index].bottom) if grounded else float(origin[1])
	sprite.position = -Vector2(float(origin[0]), bottom)
	ink.sync_pose()

func uses_video_pose() -> bool:
	return portrait[String(sprite.animation)][sprite.frame].has("source_frame")

## Current pose's fist center in world coordinates, including facing and foot registration.
## Call after update_motion. The first hand carries bow, sword or axe; the second draws the bowstring.
func hand_socket_global(off_hand: bool = false) -> Vector2:
	if not off_hand and ink.visible and ink.painting == "line":
		return ink.line_grip()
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
	_run_weight = 0.0
	_ground_launch = false
	_wall_launch = false
	_was_grounded = true
	_grounded = true
	_vertical = 0.0
	_action = &""
	_action_time = 0.0
	if is_instance_valid(sprite):
		ink.carry_arc = false
		ink.line_ring = -1
		ink.line_frame = -1
		ink.line_free = 0.0
		ink.stoop = 0.0
		ink.set_footing(Vector3.ZERO, 1, 0.0)
		ink.reset()
		_show_frame(&"idle", 0, true)
		ink.sync_pose()

func set_bow_pose(aim:Vector2,charge:float,active:bool,releasing:bool)->void:
	ink.set_bow(aim,charge,active,releasing)
