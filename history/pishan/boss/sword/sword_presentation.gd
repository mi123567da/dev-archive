extends Node2D
## Pure presentation. No input, collision queries, damage, cooldown, or save access.
## Mount directly below Player (world units), not below its scaled HeroVisual.

signal pose_sampled(frame_index: int, phase: String)
signal presentation_completed
signal impact_position_required(hit_count: int)

@export var contract_path := "res://sword/sword_grip_contract.json"
@export var effect_manifest_path := "res://assets/sword/effects.json"
@export var weapon_z_index := -1
@export var slash_z_index := 2
@export var impact_z_index := 3

var contract: Dictionary = {}
var socket_provenance: Dictionary = {"status": "proposed_not_body_matched"}
var _frames: Array = []
var _socket_override: Array = []
var _durations: Array = []
var _elapsed_ms := 0.0
var _weapon_fade_out_ms := 0.0
var _running := false
var _frame_index := -1
var _facing := -1
var _source_root: Node2D
var _weapon_pivot: Node2D
var _weapon: Sprite2D
var _front_blade: Sprite2D
# Texture-space split between the guard and the section covered by the fist.
const FRONT_BLADE_END_X := 374.0
var _slash: Sprite2D
var _slash_base_scale := Vector2.ONE
var _slash_textures: Array[Texture2D] = []
var _slash_durations: Array = []
var _impact_textures: Array[Texture2D] = []
var _impact_durations: Array = []
var _impact_scale_factor := 36.0 / 330.0
var _impacts: Array[Dictionary] = []
var _scale_factor := 72.0 / 410.0
var _origin := Vector2(256, 480)
var _clip_id := ""


func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_build_nodes()
	_load_contract()
	if FileAccess.file_exists(effect_manifest_path):
		configure_effect_manifest(effect_manifest_path)
	reset_transient()


func _build_nodes() -> void:
	_source_root = Node2D.new()
	_source_root.name = "SourcePixels"
	add_child(_source_root)
	_weapon_pivot = Node2D.new()
	_weapon_pivot.name = "MainHandSocket"
	_source_root.add_child(_weapon_pivot)
	_weapon = Sprite2D.new()
	_weapon.name = "HeldWeapon"
	_weapon.centered = false
	_weapon.z_index = weapon_z_index
	_weapon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_weapon_pivot.add_child(_weapon)
	_front_blade = Sprite2D.new()
	_front_blade.name = "FrontBlade"
	_front_blade.centered = false
	_front_blade.z_index = 2
	_front_blade.region_enabled = true
	_front_blade.hide()
	_weapon.add_child(_front_blade)
	_slash = Sprite2D.new()
	_slash.name = "Slash"
	_slash.centered = false
	_slash.offset = -Vector2(256, 256)
	_slash.z_index = slash_z_index
	_slash.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_source_root.add_child(_slash)


func _load_contract() -> void:
	if not FileAccess.file_exists(contract_path):
		push_warning("Sword presentation contract missing: " + contract_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(contract_path))
	if not parsed is Dictionary:
		push_warning("Sword presentation contract must be a JSON object.")
		return
	contract = parsed
	select_compatible_clip(str(contract.get("playback", {}).get("default_clip", "body_wave1_6")))
	var weapon_data: Dictionary = contract.get("held_weapon", {})
	_weapon.position = -_vector(weapon_data.get("grip_px", [400, 256]))
	_weapon_pivot.scale = Vector2.ONE * float(weapon_data.get("texture_to_actor_uniform_scale", 1.0))
	_weapon.texture = _load_texture(str(weapon_data.get("path", "")))
	_front_blade.texture = _weapon.texture
	if _weapon.texture != null:
		_front_blade.region_rect = Rect2(0, 0, FRONT_BLADE_END_X, _weapon.texture.get_height())
		_weapon.region_rect = Rect2(FRONT_BLADE_END_X, 0,
			_weapon.texture.get_width() - FRONT_BLADE_END_X, _weapon.texture.get_height())
	_scale_factor = float(contract.get("world_units_per_pixel", 72.0 / 410.0))
	_origin = _vector(contract.get("origin_px", [256, 480]))
	var slash_data: Dictionary = contract.get("effects", {}).get("slash", {})
	_slash.position = _vector(slash_data.get("suggested_anchor_actor_px", [192, 298])) - _origin
	_slash.offset = -_vector(slash_data.get("origin_px", [256, 256]))
	_impact_scale_factor = float(contract.get("effects", {}).get("impact", {}).get("world_units_per_pixel", 36.0 / 330.0))


func has_held_art() -> bool:
	return is_instance_valid(_weapon) and _weapon.texture != null and not _frames.is_empty()


func set_socket_override(frames: Array, provenance: Dictionary = {}) -> bool:
	## Geometry only: the compatible event clock and duration cannot be replaced here.
	## Caller must align real body frames. Successful parsing is not visual acceptance.
	if _running or _frames.is_empty() or frames.size() != _frames.size():
		return false
	for item: Variant in frames:
		if not item is Dictionary or not _valid_point(item.get("main_hand_px")):
			return false
		var angle: Variant = item.get("rotation_deg")
		if not (angle is int or angle is float) or not is_finite(float(angle)):
			return false
		if item.get("support_hand_px") != null and not _valid_point(item["support_hand_px"]):
			return false
	_socket_override = frames.duplicate(true)
	socket_provenance = provenance.duplicate(true)
	socket_provenance["status"] = "caller_supplied_alignment_not_verified_by_runtime"
	return true


func select_compatible_clip(clip_id: String) -> bool:
	## Suggested 215 ms windup is deliberately unavailable from runtime playback.
	if _running or not (clip_id == "body_wave1_6" or clip_id == "compat_t0"):
		return false
	var clip: Dictionary = contract.get("clips", {}).get(clip_id, {})
	if clip.is_empty() or int(clip.get("damage_time_ms", -1)) != 0:
		return false
	_frames = clip.get("frames", []).duplicate(true)
	_durations.clear()
	for frame: Dictionary in _frames:
		_durations.append(float(frame["duration_ms"]))
	_clip_id = clip_id
	_weapon_fade_out_ms = maxf(0.0, float(clip.get("weapon_fade_out_ms", 0.0)))
	_socket_override.clear()
	socket_provenance = {"status": clip.get("status", "proposed_not_body_matched")}
	return not _frames.is_empty()


func clear_socket_override() -> void:
	reset_transient()
	_socket_override.clear()
	socket_provenance = {"status": "proposed_not_body_matched"}


func set_uniform_weapon_scale(texture_to_actor_scale: float) -> bool:
	## A single fixed scale for the entire clip; never resize the body or individual poses.
	if _running or not is_finite(texture_to_actor_scale) or texture_to_actor_scale <= 0.0:
		return false
	_weapon_pivot.scale = Vector2.ONE * texture_to_actor_scale
	return true


func play_accepted_swing(direction: int, hit_count: int = 0, combo_step: int = 1) -> bool:
	## Call from sword_swung, after the original damage has already happened.
	if _frames.is_empty() or not (direction == -1 or direction == 1):
		return false
	_elapsed_ms = 0.0
	_frame_index = -1
	_facing = direction
	_source_root.scale = Vector2(-float(direction) * _scale_factor, _scale_factor)
	_running = true
	_weapon.modulate.a = 1.0
	_weapon.visible = _weapon.texture != null
	_slash.flip_v = combo_step == 2
	_slash.scale = _slash_base_scale * (1.34 if combo_step == 3 else 1.0)
	_slash.self_modulate = Color(1.18, 0.97, 0.72) if combo_step == 3 else Color.WHITE
	_sample_pose()
	_sample_slash()
	if hit_count > 0:
		impact_position_required.emit(hit_count)
	return true


func advance_unpaused(delta: float) -> void:
	## The owning controller calls this exactly once before its current physics update.
	## There is deliberately no automatic animation/process timer.
	if delta <= 0.0 or not is_finite(delta):
		return
	_advance_impacts(delta * 1000.0)
	if not _running:
		return
	_elapsed_ms += delta * 1000.0
	var remaining_ms := _total_duration(_durations) - _elapsed_ms
	if remaining_ms <= 0.0:
		_running = false
		_weapon.hide()
		_slash.hide()
		presentation_completed.emit()
		return
	if _weapon_fade_out_ms > 0.0:
		_weapon.modulate.a = minf(1.0, remaining_ms / _weapon_fade_out_ms)
	_sample_pose()
	_sample_slash()


func _sample_pose() -> void:
	var next_index := _index_for_time(_durations, _elapsed_ms)
	if next_index < 0 or next_index == _frame_index:
		return
	_frame_index = next_index
	var pose: Dictionary = _frames[_frame_index] if _socket_override.is_empty() else _socket_override[_frame_index]
	_weapon_pivot.position = _vector(pose["main_hand_px"]) - _origin
	_weapon_pivot.rotation = deg_to_rad(float(pose["rotation_deg"]))
	# In the two low follow-through poses the blade crosses the near thigh.
	# Keep only the grip behind the hand, using the same pivot for both halves.
	var blade_in_front := _clip_id == "body_wave1_6" and _frame_index in [1, 2]
	_front_blade.visible = blade_in_front
	_weapon.region_enabled = blade_in_front
	_weapon.offset.x = FRONT_BLADE_END_X if blade_in_front else 0.0
	pose_sampled.emit(_frame_index, str(_frames[_frame_index]["phase"]))


func _sample_slash() -> void:
	var index := _index_for_time(_slash_durations, _elapsed_ms)
	_slash.visible = index >= 0 and index < _slash_textures.size()
	if _slash.visible:
		_slash.texture = _slash_textures[index]


func configure_effect_manifest(path: String) -> bool:
	## {"slash":{"frames":[{"file":"res://...png","duration_ms":...}]},"impact":{...}}
	if not FileAccess.file_exists(path):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return false
	var success := true
	for kind: String in ["slash", "impact"]:
		if not data.has(kind) or not data[kind] is Dictionary:
			success = false
			continue
		var paths: Array = []
		var durations: Array = []
		var entries: Variant = data[kind].get("frames", [])
		if not entries is Array:
			return false
		for frame: Variant in entries:
			if not frame is Dictionary:
				return false
			paths.append(frame.get("file", ""))
			durations.append(frame.get("duration_ms", 0.0))
		var pixel_scale: float = float(data[kind].get("world_units_per_pixel", -1.0))
		if not configure_effect_paths(kind, paths, durations, pixel_scale):
			success = false
	return success


func configure_effect_paths(kind: String, paths: Array, durations_ms: Array, world_units_per_pixel: float = -1.0) -> bool:
	## Missing or invalid art is rejected; no substitute raster or procedural art is made.
	if not (kind == "slash" or kind == "impact") or paths.is_empty() or paths.size() != durations_ms.size():
		return false
	if world_units_per_pixel != -1.0 and (not is_finite(world_units_per_pixel) or world_units_per_pixel <= 0.0):
		return false
	var textures: Array[Texture2D] = []
	for index: int in range(paths.size()):
		var duration: Variant = durations_ms[index]
		if not (duration is int or duration is float) or not is_finite(float(duration)) or float(duration) <= 0.0:
			return false
		var texture := _load_texture(str(paths[index]))
		if texture == null or texture.get_size() != Vector2(512, 512):
			return false
		textures.append(texture)
	# Preserve the accepted 160 ms visual window independently of frame count.
	if not is_equal_approx(_total_duration(durations_ms), 160.0):
		return false
	if kind == "slash":
		_slash_textures = textures
		_slash_durations = durations_ms.duplicate()
		if world_units_per_pixel != -1.0:
			_slash_base_scale = Vector2.ONE * (world_units_per_pixel / _scale_factor)
			_slash.scale = _slash_base_scale
	else:
		_impact_textures = textures
		_impact_durations = durations_ms.duplicate()
		if world_units_per_pixel != -1.0:
			_impact_scale_factor = world_units_per_pixel
	return true


func show_impact(world_position: Vector2, direction: int = -1) -> bool:
	## Call only with a position supplied by the actual contact system.
	if _impact_textures.is_empty() or not world_position.is_finite() or not (direction == -1 or direction == 1):
		return false
	var sprite := Sprite2D.new()
	sprite.name = "Impact"
	sprite.centered = false
	sprite.offset = -Vector2(256, 256)
	sprite.z_index = impact_z_index
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(sprite)
	sprite.set_as_top_level(true)
	sprite.global_position = world_position
	sprite.scale = Vector2(-float(direction) * _impact_scale_factor, _impact_scale_factor)
	sprite.texture = _impact_textures[0]
	_impacts.append({"sprite": sprite, "elapsed_ms": 0.0})
	return true


func _advance_impacts(delta_ms: float) -> void:
	for index: int in range(_impacts.size() - 1, -1, -1):
		var state: Dictionary = _impacts[index]
		state["elapsed_ms"] = float(state["elapsed_ms"]) + delta_ms
		var frame := _index_for_time(_impact_durations, float(state["elapsed_ms"]))
		var sprite: Sprite2D = state["sprite"]
		if frame < 0:
			sprite.hide()
			sprite.queue_free()
			_impacts.remove_at(index)
		else:
			sprite.texture = _impact_textures[frame]


func reset_transient() -> void:
	_running = false
	_elapsed_ms = 0.0
	_frame_index = -1
	if is_instance_valid(_weapon):
		_weapon.hide()
		_slash.hide()
	for state: Dictionary in _impacts:
		var sprite: Sprite2D = state["sprite"]
		sprite.hide()
		sprite.queue_free()
	_impacts.clear()


func debug_state() -> Dictionary:
	return {"running": _running, "elapsed_ms": _elapsed_ms, "frame_index": _frame_index, "clip_id": _clip_id,
		"facing": _facing, "socket_position_source": _weapon_pivot.position,
		"socket_position_world_local": _source_root.transform * _weapon_pivot.position,
		"weapon_rotation_deg": rad_to_deg(_weapon_pivot.rotation),
		"weapon_uniform_scale": _weapon_pivot.scale.x,
		"slash_visible": _slash.visible, "active_impacts": _impacts.size(),
		"socket_status": socket_provenance.get("status", "unknown")}


func _index_for_time(durations: Array, elapsed_ms: float) -> int:
	if elapsed_ms < 0.0:
		return -1
	var end := 0.0
	for index: int in range(durations.size()):
		end += float(durations[index])
		if elapsed_ms < end:
			return index
	return -1


func _total_duration(durations: Array) -> float:
	var total := 0.0
	for duration: Variant in durations:
		total += float(duration)
	return total


func _load_texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _vector(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))


func _valid_point(value: Variant) -> bool:
	if not value is Array or value.size() != 2:
		return false
	for coordinate: Variant in value:
		if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)):
			return false
		if float(coordinate) < 0.0 or float(coordinate) > 512.0:
			return false
	return true
