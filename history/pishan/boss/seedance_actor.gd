extends Node2D
## Uses the user's supplied video pixels. Physics selects phases, never video root motion.
const ROOT := "res://assets/hero_seedance/"
static var shared_frames: SpriteFrames
static var manifest: Dictionary
var sprite: AnimatedSprite2D
var motion_state: StringName = &"idle"
var _time := 0.0
var _was_grounded := true
var _land_time := 0.0
var _last_vertical := 0.0

func _ready() -> void:
	if shared_frames == null:
		manifest = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "manifest.json"))
		shared_frames = SpriteFrames.new()
		shared_frames.remove_animation(&"default")
		for clip in manifest.clips:
			shared_frames.add_animation(clip)
			shared_frames.set_animation_loop(clip, bool(manifest.clips[clip].loop))
			for frame_data in manifest.clips[clip].frames:
				shared_frames.add_frame(clip, load(ROOT + String(frame_data.file)))
	sprite = AnimatedSprite2D.new()
	sprite.name = "VideoFrames"
	sprite.sprite_frames = shared_frames
	sprite.centered = false
	sprite.position = -Vector2(256,480)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(sprite)
	reset_motion()

func update_motion(grounded: bool, horizontal: float, vertical: float, wall: bool, delta: float) -> void:
	if grounded and not _was_grounded:
		_land_time = 0.12
	var state: StringName
	if grounded:
		state = &"land" if _land_time > 0.0 else (&"run" if absf(horizontal) > 260.0 else (&"walk" if absf(horizontal) > 5.0 else &"idle"))
	else:
		state = &"wall" if wall else (&"rise" if vertical < -160.0 else (&"airborne" if vertical < 120.0 else &"fall"))
	if state != motion_state or (state == &"rise" and vertical < _last_vertical - 200.0):
		_time = 0.0
		motion_state = state
	else:
		_time += delta
	if state in [&"idle", &"walk", &"run"]:
		sprite.animation = state
		# Source sampling intervals are preserved; a full run cycle covers this video.
		var data: Dictionary = manifest.clips[String(state)]
		var times: Array = data.source_timepoints_s
		var duration: float = float(times[-1]) - float(times[0]) + (float(times[-1])-float(times[0])) / maxf(1.0, times.size()-1)
		var phase := fmod(_time, duration)
		var selected := 0
		for index in times.size():
			if float(times[index])-float(times[0]) <= phase:
				selected = index
		sprite.frame = selected
	else:
		sprite.animation = &"jump"
		var phase_name := "airborne" if state == &"wall" else String(state)
		var indices: Array = manifest.clips.jump.phases[phase_name]
		if state == &"airborne":
			# The apex lasts about 0.19s: map its actual velocity interval to all
			# authored poses, instead of truncating a 65ms-per-frame sequence.
			var progress := clampf((vertical + 160.0) / 280.0, 0.0, 1.0)
			var frame_count := int(indices[1]) - int(indices[0]) + 1
			sprite.frame = mini(int(indices[1]), int(indices[0]) + int(progress * frame_count))
		else:
			var frame_duration := 0.12 / float(int(indices[1]) - int(indices[0]) + 1) if state == &"land" else 0.065
			sprite.frame = int(indices[0]) if state == &"wall" else mini(int(indices[1]), int(indices[0]) + int(_time/frame_duration))
	# Count down after sampling so the landing's first tick is not discarded.
	_land_time = maxf(0.0, _land_time-delta)
	# Remove the remaining source foot-line bob only while physically grounded.
	# Air poses keep their authored leg positions relative to the stable root.
	var clip: Dictionary = manifest.clips[String(sprite.animation)]
	var bounds: Array = clip.frames[sprite.frame].output_bbox_xyxy
	sprite.position.y = -float(bounds[3]) if grounded else -480.0
	_was_grounded = grounded
	_last_vertical = vertical

func pause_motion() -> void:
	# Frame time advances only from the player's unpaused physics update.
	pass

func reset_motion() -> void:
	motion_state = &"idle"
	_time = 0.0
	_land_time = 0.0
	_was_grounded = true
	_last_vertical = 0.0
	if is_instance_valid(sprite):
		sprite.animation = &"idle"
		sprite.frame = 0
		sprite.position.y = -float(manifest.clips.idle.frames[0].output_bbox_xyxy[3])
