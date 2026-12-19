extends Node2D
## Region-scoped parallax art. It owns Sprite2D visuals only; collision stays with the map.

const DEFAULT_MANIFEST_PATH := "res://assets/map/huashan-hd/manifest.json"
const REQUIRED_REGIONS := ["mountain", "underworld"]
const SKY_DEPTH_SCRIPT := preload("res://maps/sky_depth/sky_depth.gd")
const PRODUCTION_ART_PREFIXES := [
	"res://assets/map/huashan-hd/",
	"res://assets/map/districts_v2/"
]
const FALLBACK_SKY_DISPLAY_SIZE := Vector2(1350.982, 900.655)

@export_file("*.json") var manifest_path := DEFAULT_MANIFEST_PATH

var active_region := ""
var last_error := ""
var manifest_data: Dictionary = {}
var _region_layers: Dictionary = {}
var _texture_cache: Dictionary = {} # Keep visited layers alive across region switches.
var _layer_data: Array[Dictionary] = []
var _layer_sprites: Array[Array] = []
var _layer_parallax_offsets: Array[Vector2] = []
var _sky_depth_config: Dictionary = {}
var _sky_depth: Node2D = null
var _paused := false
var _region_built := false
var _camera_sampled := false
var _previous_camera_center := Vector2.ZERO
var _region_camera_origin := Vector2.ZERO
var _last_camera_center := Vector2.ZERO
var _last_viewport_world_size := Vector2.ZERO

func _ready() -> void:
	if manifest_path.is_empty():
		return
	if load_manifest(manifest_path):
		var initial_region := String(manifest_data.get("default_region", "mountain"))
		if not set_region(initial_region):
			push_error("PaintedHDArt: could not activate initial region '%s'" % initial_region)

func load_manifest(path: String = DEFAULT_MANIFEST_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("manifest could not be opened: %s" % path)
	var parser := JSON.new()
	var parse_error := parser.parse(file.get_as_text())
	if parse_error != OK:
		return _fail("manifest JSON parse failed at line %d: %s" % [parser.get_error_line(), parser.get_error_message()])
	if not parser.data is Dictionary:
		return _fail("manifest root must be an object")
	return configure_manifest(parser.data)

func configure_manifest(data: Dictionary) -> bool:
	var regions: Variant = data.get("regions", null)
	if not regions is Dictionary:
		return _fail("manifest must contain a regions object")
	for region_name in REQUIRED_REGIONS:
		if not regions.has(region_name) or not regions[region_name] is Array:
			return _fail("manifest region '%s' must contain a layers array" % region_name)
		for layer_index in range(regions[region_name].size()):
			var layer: Variant = regions[region_name][layer_index]
			if not _validate_layer(layer, region_name, layer_index):
				return false
	manifest_data = data.duplicate(true)
	_region_layers = regions.duplicate(true)
	_sky_depth_config = _resolve_sky_depth_config(data)
	_texture_cache.clear()
	if not active_region.is_empty():
		_clear_sprites()
		active_region = ""
	last_error = ""
	return true

func set_region(region: String) -> bool:
	if not _region_layers.has(region):
		return _fail("manifest has no layers for region '%s'" % region)
	if active_region == region and _region_built:
		return true
	_clear_sprites()
	active_region = region
	_layer_data.clear()
	_layer_sprites.clear()
	_layer_parallax_offsets.clear()
	for index in range(_region_layers[region].size()):
		var config: Dictionary = _region_layers[region][index].duplicate(true)
		var image_path := String(config.image)
		if not ResourceLoader.exists(image_path):
			return _fail("layer '%s' image does not exist: %s" % [String(config.id), image_path])
		var texture := _texture_cache.get(image_path) as Texture2D
		if texture == null:
			texture = load(image_path) as Texture2D
		if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
			return _fail("layer '%s' image is not a readable Texture2D: %s" % [String(config.id), image_path])
		_texture_cache[image_path] = texture
		var display_size := _as_vector2(config.display_size)
		var sprites: Array[Sprite2D] = []
		var sprite := Sprite2D.new()
		sprite.name = "HDArt_%s" % String(config.id)
		sprite.texture = texture
		sprite.centered = true
		sprite.scale = display_size / Vector2(texture.get_size())
		sprite.z_index = int(config.get("z", -100))
		sprite.modulate = _tint_for(config)
		add_child(sprite)
		sprites.append(sprite)
		_layer_data.append(config)
		_layer_sprites.append(sprites)
		_layer_parallax_offsets.append(Vector2.ZERO)
	_camera_sampled = false
	_update_plate_positions()
	_region_built = true
	_build_sky_depth(region)
	return true

## screen_center is the camera center in world coordinates; viewport size is also in world units.
## Each layer's parallax component is the fraction of camera travel seen as opposite screen drift.
func update_camera(screen_center: Vector2, viewport_world_size: Vector2) -> void:
	if viewport_world_size.x <= 0.0 or viewport_world_size.y <= 0.0:
		_fail("viewport_world_size must be positive")
		return
	if not _camera_sampled:
		_previous_camera_center = screen_center
		_region_camera_origin = screen_center
		_camera_sampled = true
	else:
		var camera_delta := screen_center - _previous_camera_center
		for index in range(_layer_data.size()):
			var config: Dictionary = _layer_data[index]
			var parallax := _as_vector2(config.parallax)
			_layer_parallax_offsets[index].y -= camera_delta.y * parallax.y
		_previous_camera_center = screen_center
	_last_camera_center = screen_center
	_last_viewport_world_size = viewport_world_size
	_update_plate_positions()
	if is_instance_valid(_sky_depth):
		_sky_depth.bind_map_art(self)
		_sky_depth.call("update_camera", to_local(screen_center), viewport_world_size)

func get_layer_metrics(layer_id: String) -> Dictionary:
	for index in range(_layer_data.size()):
		var config := _layer_data[index]
		if String(config.id) != layer_id:
			continue
		var texture: Texture2D = _layer_sprites[index][0].texture
		var texture_size := Vector2(texture.get_size())
		var display_size := _as_vector2(config.display_size)
		var native_visible := Vector2.ZERO
		if _last_viewport_world_size.x > 0.0 and _last_viewport_world_size.y > 0.0:
			native_visible = Vector2(
				minf(texture_size.x, _last_viewport_world_size.x * texture_size.x / display_size.x),
				minf(texture_size.y, _last_viewport_world_size.y * texture_size.y / display_size.y)
			)
		return {
			"id": layer_id,
			"image": String(config.image),
			"texture_size": texture_size,
			"display_size": display_size,
			"scale": display_size / texture_size,
			"native_pixels_visible": native_visible,
			"sprite_count": _layer_sprites[index].size(),
			"tint": _tint_for(config),
			"vertical_center_offset": _vertical_center_offset(index),
			"vertical_coverage": display_size.y >= _last_viewport_world_size.y,
			"parallax": _as_vector2(config.parallax),
			"z": int(config.get("z", -100)),
			"repeat_x": bool(config.get("repeat_x", false)),
			"repeat_mode": String(config.get("repeat_mode", "repeat"))
		}
	return {}

## Pause is owned by the map/session layer. PaintedHDArt forwards it to the
## animated atmosphere so a menu-held camera freezes instead of drifting.
func set_paused(value: bool) -> void:
	_paused = value
	if is_instance_valid(_sky_depth):
		_sky_depth.call("set_paused", value)

func is_paused() -> bool:
	return _paused

func has_sky_depth() -> bool:
	return is_instance_valid(_sky_depth)

func get_sky_depth_metrics() -> Dictionary:
	if is_instance_valid(_sky_depth):
		return _sky_depth.call("get_metrics")
	return {}

func _resolve_sky_depth_config(data: Dictionary) -> Dictionary:
	var override: Variant = data.get("sky_depth", null)
	if override is Dictionary:
		if not bool(override.get("enabled", true)):
			return {}
		var resolved: Dictionary = override.duplicate(true)
		resolved["enabled"] = true
		return resolved
	var regions: Variant = data.get("regions", {})
	if not regions is Dictionary:
		return {}
	for region_name in regions:
		var layers: Variant = regions[region_name]
		if not layers is Array:
			continue
		for layer in layers:
			if not layer is Dictionary:
				continue
			var image := String(layer.get("image", ""))
			for prefix in PRODUCTION_ART_PREFIXES:
				if image.begins_with(prefix):
					return {"enabled": true, "mode": "auto"}
	return {}

func _resolve_sky_depth_profile(region: String) -> String:
	var forced := String(_sky_depth_config.get("profile", ""))
	if not forced.is_empty():
		return forced
	var profiles: Variant = _sky_depth_config.get("profiles", null)
	if profiles is Dictionary:
		if profiles.has(region):
			return String(profiles[region])
		if profiles.has(String(name)):
			return String(profiles[String(name)])
	var haystack := (region + " " + String(name)).to_lower()
	for config in _layer_data:
		haystack += " " + String(config.get("image", "")).to_lower()
	if haystack.contains("underworld"):
		return "underworld"
	if haystack.contains("summit"):
		return "summit"
	if haystack.contains("east"):
		return "east"
	if haystack.contains("west") or haystack.contains("forge"):
		return "west"
	if haystack.contains("foothill"):
		return "foothill"
	return "mountain"

func _build_sky_depth(region: String) -> void:
	_clear_sky_depth()
	if _sky_depth_config.is_empty() or _layer_data.is_empty():
		return
	var depth := SKY_DEPTH_SCRIPT.new()
	depth.name = "SkyDepth"
	add_child(depth)
	var profile_name := _resolve_sky_depth_profile(region)
	var intensity := float(_sky_depth_config.get("intensity", 1.0))
	depth.call("configure", profile_name, _layer_data, _sky_display_size(), intensity)
	_sky_depth = depth
	depth.call("set_paused", _paused)
	if _last_viewport_world_size.x > 0.0 and _last_viewport_world_size.y > 0.0:
		depth.call("update_camera", to_local(_last_camera_center), _last_viewport_world_size)

func _sky_display_size() -> Vector2:
	for config in _layer_data:
		if String(config.get("id", "")).to_lower() == "sky":
			return _as_vector2(config.get("display_size", [FALLBACK_SKY_DISPLAY_SIZE.x, FALLBACK_SKY_DISPLAY_SIZE.y]))
	for config in _layer_data:
		if String(config.get("image", "")).to_lower().contains("sky"):
			return _as_vector2(config.get("display_size", [FALLBACK_SKY_DISPLAY_SIZE.x, FALLBACK_SKY_DISPLAY_SIZE.y]))
	if not _layer_data.is_empty():
		return _as_vector2(_layer_data[0].get("display_size", [FALLBACK_SKY_DISPLAY_SIZE.x, FALLBACK_SKY_DISPLAY_SIZE.y]))
	return FALLBACK_SKY_DISPLAY_SIZE

func _clear_sky_depth() -> void:
	if is_instance_valid(_sky_depth):
		remove_child(_sky_depth)
		_sky_depth.free()
	_sky_depth = null

func _update_plate_positions() -> void:
	for layer_index in range(_layer_data.size()):
		var config := _layer_data[layer_index]
		var sprites: Array = _layer_sprites[layer_index]
		var display_size := _as_vector2(config.display_size)
		var repeat_x := bool(config.get("repeat_x", false))
		var repeat_mode := String(config.get("repeat_mode", "repeat"))
		var desired_count := 1
		if repeat_x and _last_viewport_world_size.x > 0.0:
			desired_count = ceili(_last_viewport_world_size.x / display_size.x) + 2
		_resize_sprite_plates(layer_index, desired_count)
		var anchor := _as_vector2(config.get("anchor", [0.5, 0.5]))
		var offset := _as_vector2(config.get("offset", [0.0, 0.0]))
		var anchor_delta := (anchor.x - 0.5) * (_last_viewport_world_size.x - display_size.x)
		var vertical_offset := _vertical_center_offset(layer_index)
		var parallax_x := _as_vector2(config.parallax).x
		var stable_x_offset := -(_last_camera_center.x - _region_camera_origin.x) * parallax_x
		var center_x := _last_camera_center.x + stable_x_offset + anchor_delta + offset.x
		var center := Vector2(center_x, _last_camera_center.y + vertical_offset)
		var first_tile_index := 0
		if repeat_x and _last_viewport_world_size.x > 0.0:
			var view_left := _last_camera_center.x - _last_viewport_world_size.x * 0.5
			var first_visible_tile := floori((view_left - center_x + display_size.x * 0.5) / display_size.x)
			first_tile_index = first_visible_tile - 1
		for plate_index in range(sprites.size()):
			var sprite: Sprite2D = sprites[plate_index]
			var tile_index := first_tile_index + plate_index
			sprite.position = to_local(center + Vector2(float(tile_index) * display_size.x, 0.0))
			sprite.flip_h = repeat_mode == "mirror" and posmod(tile_index, 2) == 1
			sprite.visible = true

func _resize_sprite_plates(layer_index: int, desired_count: int) -> void:
	var sprites: Array = _layer_sprites[layer_index]
	var config := _layer_data[layer_index]
	var texture: Texture2D = sprites[0].texture
	while sprites.size() > desired_count:
		var extra: Sprite2D = sprites.pop_back()
		extra.queue_free()
	while sprites.size() < desired_count:
		var sprite := Sprite2D.new()
		sprite.name = "HDArt_%s_Plate%d" % [String(config.id), sprites.size()]
		sprite.texture = texture
		sprite.centered = true
		sprite.scale = _as_vector2(config.display_size) / Vector2(texture.get_size())
		sprite.z_index = int(config.get("z", -100))
		sprite.modulate = _tint_for(config)
		add_child(sprite)
		sprites.append(sprite)

func _clear_sprites() -> void:
	_clear_sky_depth()
	for sprites in _layer_sprites:
		for sprite in sprites:
			if is_instance_valid(sprite):
				remove_child(sprite)
				sprite.free()
	_layer_sprites.clear()
	_layer_data.clear()
	_layer_parallax_offsets.clear()
	_region_built = false

func _validate_layer(value: Variant, region: String, layer_index: int) -> bool:
	if not value is Dictionary:
		return _fail("region '%s' layer %d must be an object" % [region, layer_index])
	for key in ["id", "image", "parallax", "display_size"]:
		if not value.has(key):
			return _fail("region '%s' layer %d is missing '%s'" % [region, layer_index, key])
	if String(value.id).is_empty() or String(value.image).is_empty():
		return _fail("region '%s' layer %d requires non-empty id and image" % [region, layer_index])
	for key in ["parallax", "display_size"]:
		if not _is_vector2_value(value[key]):
			return _fail("region '%s' layer '%s' '%s' must be a 2-number array" % [region, String(value.id), key])
	if _as_vector2(value.display_size).x <= 0.0 or _as_vector2(value.display_size).y <= 0.0:
		return _fail("region '%s' layer '%s' display_size must be positive" % [region, String(value.id)])
	for key in ["anchor", "offset"]:
		if value.has(key) and not _is_vector2_value(value[key]):
			return _fail("region '%s' layer '%s' '%s' must be a 2-number array" % [region, String(value.id), key])
	if value.has("repeat_x") and not value.repeat_x is bool:
		return _fail("region '%s' layer '%s' repeat_x must be a boolean" % [region, String(value.id)])
	if value.has("repeat_mode") and not String(value.repeat_mode) in ["repeat", "mirror"]:
		return _fail("region '%s' layer '%s' repeat_mode must be 'repeat' or 'mirror'" % [region, String(value.id)])
	if value.has("z") and not value.z is int and not value.z is float:
		return _fail("region '%s' layer '%s' z must be numeric" % [region, String(value.id)])
	if value.has("tint"):
		if not value.tint is Array or value.tint.size() != 4:
			return _fail("region '%s' layer '%s' tint must be a 4-number array" % [region, String(value.id)])
		for channel in value.tint:
			if (not channel is int and not channel is float) or float(channel) < 0.0 or float(channel) > 1.0:
				return _fail("region '%s' layer '%s' tint channels must be numbers from 0 to 1" % [region, String(value.id)])
	return true

func _vertical_center_offset(layer_index: int) -> float:
	var config: Dictionary = _layer_data[layer_index]
	var display_height := _as_vector2(config.display_size).y
	var anchor_y := _as_vector2(config.get("anchor", [0.5, 0.5])).y
	var offset_y := float(config.get("offset", [0.0, 0.0])[1])
	var anchor_delta_y := (anchor_y - 0.5) * (_last_viewport_world_size.y - display_height)
	var desired_offset := _layer_parallax_offsets[layer_index].y + anchor_delta_y + offset_y
	var coverage_margin := maxf(0.0, (display_height - _last_viewport_world_size.y) * 0.5)
	return clampf(desired_offset, -coverage_margin, coverage_margin)

func _tint_for(config: Dictionary) -> Color:
	var tint: Variant = config.get("tint", [1.0, 1.0, 1.0, 1.0])
	return Color(float(tint[0]), float(tint[1]), float(tint[2]), float(tint[3]))

func _is_vector2_value(value: Variant) -> bool:
	return value is Array and value.size() == 2 and (value[0] is int or value[0] is float) and (value[1] is int or value[1] is float)

func _as_vector2(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	return Vector2(float(value[0]), float(value[1]))

func _fail(message: String) -> bool:
	last_error = message
	push_error("PaintedHDArt: " + message)
	return false
