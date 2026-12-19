extends Node2D
## Visual-only player. The owner supplies unpaused physics time.
const ARROW_LAUNCH_BLEND_SECONDS := 0.060
var _clips: Dictionary = {}
var _textures: Dictionary = {}
var _sprite: Sprite2D
var _root := ""
var _action := ""
var _time := 0.0
var _finished := false
var _selected_frame: Dictionary = {}
var _arrow_launch_offset := Vector2.ZERO

func configure(manifest_path: String) -> bool:
	if not FileAccess.file_exists(manifest_path):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not parsed is Dictionary or not parsed.has("clips"):
		return false
	_root = manifest_path.get_base_dir() + "/"
	_clips = parsed.clips
	for clip in _clips.values():
		for frame in clip.frames:
			var path := _root + String(frame.file)
			if not ResourceLoader.exists(path):
				return false
			_textures[path] = load(path)
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_sprite)
	visible = false
	return true

func has_clip(action: String) -> bool:
	return _clips.has(action) and not _clips[action].frames.is_empty()

func play(action: String) -> bool:
	if not has_clip(action):
		return false
	_action = action
	_time = 0.0
	_finished = false
	_arrow_launch_offset = Vector2.ZERO
	visible = true
	_sample()
	return true

func advance(delta: float) -> void:
	if _action.is_empty() or _finished:
		return
	_time += maxf(0.0, delta)
	_sample()

func align_arrow_tail_at_launch(world_nock: Vector2) -> void:
	if _action != "arrow_flight":
		return
	var tail: Array = _selected_frame.shaft_tail_socket_px
	var tail_position := _sprite.position + Vector2(float(tail[0]), float(tail[1]))
	# Offset the artwork only. Collision and forward motion stay on the Bullet.
	_arrow_launch_offset = to_local(world_nock) - tail_position
	_sample()

func reset_visual() -> void:
	_action = ""
	_time = 0.0
	_finished = false
	visible = false

func is_finished() -> bool:
	return _finished

func current_action() -> String:
	return _action

func visual_state() -> Dictionary:
	return {"action": _action, "time_s": _time, "source_index": int(_selected_frame.get("index", -1)), "visible": visible}

func _on_frame_sampled(_frame: Dictionary) -> void:
	pass

func _sample() -> void:
	var clip: Dictionary = _clips[_action]
	var frames: Array = clip.frames
	var duration := 0.0
	for frame in frames:
		duration += float(frame.duration_ms) / 1000.0
	if duration <= 0.0:
		reset_visual()
		return
	var sample_time := fmod(_time, duration) if bool(clip.get("loop", false)) else minf(_time, duration)
	var selected: Dictionary = frames[-1]
	var cursor := 0.0
	for frame in frames:
		cursor += float(frame.duration_ms) / 1000.0
		if sample_time < cursor:
			selected = frame
			break
	_sprite.texture = _textures[_root + String(selected.file)]
	_selected_frame = selected
	var origin: Array = selected.get("origin_px", clip.origin_px)
	_sprite.position = -Vector2(float(origin[0]), float(origin[1]))
	if _arrow_launch_offset != Vector2.ZERO:
		_sprite.position += _arrow_launch_offset * (1.0 - clampf(_time / ARROW_LAUNCH_BLEND_SECONDS, 0.0, 1.0))
	_on_frame_sampled(selected)
	_finished = not bool(clip.get("loop", false)) and _time >= duration
	if _finished and bool(clip.get("hide_on_finish", false)):
		visible = false
