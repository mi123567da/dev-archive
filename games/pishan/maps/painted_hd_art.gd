extends Node2D
## Region-scoped parallax art. It owns Sprite2D visuals only; collision stays with the map.

const DEFAULT_MANIFEST_PATH := "res://assets/map/huashan-hd/manifest.json"
const REQUIRED_REGIONS := ["mountain", "underworld"]
const SKY_DEPTH_SCRIPT := preload("res://maps/sky_depth/sky_depth.gd")
const PRODUCTION_ART_PREFIXES := [
	"res://assets/map/huashan-hd/",
	"res://assets/map/districts_v2/",
	"res://assets/map/youming-08/"
]
const FALLBACK_SKY_DISPLAY_SIZE := Vector2(1350.982, 900.655)
const MOUNTAIN_ORIGIN := Vector2(5857.5, 3820.0)
const UNDERWORLD_ORIGIN := Vector2(6270.0, 5778.75)
const EDGE_PAD := 1.0

class PlateLayout:
	var authored_size: Vector2
	var size: Vector2
	var anchor: Vector2
	var offset: Vector2
	var parallax: Vector2
	var repeat_x: bool
	var mirror: bool
	var pan_margin := 0.0
	var vertical_offset: float = 0.0

@export_file("*.json") var manifest_path := DEFAULT_MANIFEST_PATH

var active_region := ""
var last_error := ""
var manifest_data: Dictionary = {}
var _region_layers: Dictionary = {}
var _texture_cache: Dictionary = {} # Keep visited layers alive across region switches.
var _layer_data: Array[Dictionary] = []
var _layer_sprites: Array[Array] = []
var _layouts: Array[PlateLayout] = []
var _ridge_rate := 0.0
var _sky_depth_config: Dictionary = {}
var _sky_depth: SKY_DEPTH_SCRIPT
var _paused := false
var _region_built := false
var _production := false
var _needs_origin := true
var _origin := Vector2.ZERO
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
	_production = false
	_ridge_rate = 0.0
	for index in range(_region_layers[region].size()):
		var config: Dictionary = _region_layers[region][index].duplicate(true)
		var image_path := String(config.image)
		if _is_production_image(image_path):
			_production = true
		if not ResourceLoader.exists(image_path):
			return _fail("layer '%s' image does not exist: %s" % [String(config.id), image_path])
		var texture := _texture_cache.get(image_path) as Texture2D
		if texture == null:
			texture = load(image_path) as Texture2D
		if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
			return _fail("layer '%s' image is not a readable Texture2D: %s" % [String(config.id), image_path])
		_texture_cache[image_path] = texture
		var layout := PlateLayout.new()
		layout.authored_size = _as_vector2(config.display_size)
		layout.anchor = _as_vector2(config.get("anchor", Vector2(0.5, 0.5)))
		layout.offset = _as_vector2(config.get("offset", Vector2.ZERO))
		layout.parallax = _as_vector2(config.parallax)
		layout.repeat_x = bool(config.get("repeat_x", false))
		layout.mirror = String(config.get("repeat_mode", "repeat")) == "mirror"
		if region == "mountain" and _production and layout.repeat_x and layout.mirror and config.id in ["far", "mid"]:
			# The original framing leaves 6.9% of each ridge beyond either edge.
			layout.pan_margin = layout.authored_size.x * 0.067
			_ridge_rate = maxf(_ridge_rate, absf(layout.parallax.x))
		var sprites: Array[Sprite2D] = []
		var sprite := Sprite2D.new()
		sprite.name = "HDArt_%s" % String(config.id)
		sprite.texture = texture
		sprite.centered = true
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.z_index = int(config.get("z", -100))
		sprite.modulate = _tint_for(config)
		add_child(sprite)
		sprites.append(sprite)
		_layer_data.append(config)
		_layer_sprites.append(sprites)
		_layouts.append(layout)
	_needs_origin = not _production
	_origin = UNDERWORLD_ORIGIN if region == "underworld" else MOUNTAIN_ORIGIN
	if _needs_origin:
		_origin = _last_camera_center
	_update_plate_positions(true)
	_region_built = true
	_build_sky_depth(region)
	return true

## screen_center is the camera center in world coordinates; viewport size is also in world units.
## Each layer's parallax component is the fraction of camera travel seen as opposite screen drift.
func update_camera(screen_center: Vector2, viewport_world_size: Vector2) -> void:
	if viewport_world_size.x <= 0.0 or viewport_world_size.y <= 0.0:
		_fail("viewport_world_size must be positive")
		return
	var resized := viewport_world_size != _last_viewport_world_size
	if _needs_origin:
		_origin = screen_center
		_needs_origin = false
	elif not resized and screen_center == _last_camera_center:
		return
	_last_camera_center = screen_center
	_last_viewport_world_size = viewport_world_size
	_update_plate_positions(resized)
	if is_instance_valid(_sky_depth):
		_sky_depth.bind_map_art(self)
		_sky_depth.update_camera(to_local(screen_center), viewport_world_size, _layouts[0].size)

func set_plates_visible(value: bool) -> void:
	for sprites: Array in _layer_sprites:
		for sprite: Sprite2D in sprites:
			sprite.visible = value

func set_layer_style(layer_id: String, tint: Color, surface: Material = null) -> void:
	for index in _layer_data.size():
		if String(_layer_data[index].id) == layer_id:
			for sprite: Sprite2D in _layer_sprites[index]:
				sprite.modulate = tint
				sprite.material = surface
			return

func get_layer_metrics(layer_id: String) -> Dictionary:
	for index in range(_layer_data.size()):
		var config := _layer_data[index]
		if String(config.id) != layer_id:
			continue
		var texture: Texture2D = _layer_sprites[index][0].texture
		var texture_size := Vector2(texture.get_size())
		var layout: PlateLayout = _layouts[index]
		var tile_size: Vector2 = layout.size
		var native_visible := Vector2.ZERO
		if _last_viewport_world_size.x > 0.0 and _last_viewport_world_size.y > 0.0:
			native_visible = Vector2(
				minf(texture_size.x, _last_viewport_world_size.x * texture_size.x / tile_size.x),
				minf(texture_size.y, _last_viewport_world_size.y * texture_size.y / tile_size.y)
			)
		return {
			"id": layer_id,
			"image": String(config.image),
			"texture_size": texture_size,
			"display_size": _as_vector2(config.display_size),
			"tile_size": tile_size,
			"scale": tile_size / texture_size,
			"native_pixels_visible": native_visible,
			"sprite_count": _layer_sprites[index].size(),
			"tint": _tint_for(config),
			"vertical_center_offset": layout.vertical_offset,
			"vertical_coverage": tile_size.y >= _last_viewport_world_size.y,
			"parallax": layout.parallax,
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
		_sky_depth.set_paused(value)

func is_paused() -> bool:
	return _paused

func has_sky_depth() -> bool:
	return is_instance_valid(_sky_depth)

func get_sky_depth_metrics() -> Dictionary:
	if is_instance_valid(_sky_depth):
		return _sky_depth.get_metrics()
	return {}

func _is_production_image(image: String) -> bool:
	for prefix: String in PRODUCTION_ART_PREFIXES:
		if image.begins_with(prefix):
			return true
	return false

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
			if _is_production_image(String(layer.get("image", ""))):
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
	depth.configure(profile_name, _layer_data, _sky_display_size(), intensity)
	_sky_depth = depth
	depth.set_paused(_paused)
	depth.bind_map_art(self)
	if _last_viewport_world_size.x > 0.0 and _last_viewport_world_size.y > 0.0:
		depth.update_camera(to_local(_last_camera_center), _last_viewport_world_size, _layouts[0].size)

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

func _update_plate_positions(resized: bool) -> void:
	var travel := _last_camera_center - _origin
	var view := _last_viewport_world_size
	var world_to_local := global_transform.affine_inverse()
	for layer_index in _layouts.size():
		var layout: PlateLayout = _layouts[layer_index]
		if resized:
			_resize_sprite_plates(layer_index, layout)
		var sprites: Array = _layer_sprites[layer_index]
		var width: float = layout.size.x
		var margin := maxf(0.0, (layout.size.y - view.y) * 0.5)
		var relative := (layout.anchor - Vector2(0.5, 0.5)) * (view - layout.size)
		relative += layout.offset - travel * layout.parallax
		if _production:
			margin = maxf(0.0, margin - EDGE_PAD)
			if layout.repeat_x:
				var period := width * 2.0 if layout.mirror else width
				relative.x -= roundf(relative.x / period) * period
			else:
				var horizontal_margin := maxf(0.0, (width - view.x) * 0.5 - EDGE_PAD)
				relative.x = clampf(relative.x, -horizontal_margin, horizontal_margin)
		layout.vertical_offset = clampf(relative.y, -margin, margin)
		var first_tile := 0
		if not _production and layout.repeat_x and view.x > 0.0:
			first_tile = floori((0.5 * (width - view.x) - relative.x) / width) - 1
		var center_x: float = _last_camera_center.x + relative.x
		var center_y: float = _last_camera_center.y + layout.vertical_offset
		for plate_index in sprites.size():
			var sprite: Sprite2D = sprites[plate_index]
			var tile_index := first_tile + plate_index
			sprite.position = world_to_local * Vector2(center_x + tile_index * width, center_y)
			sprite.flip_h = layout.mirror and posmod(tile_index, 2) == 1
			if layout.pan_margin > 0.0 and sprite.region_enabled:
				# Ease both ridges together inside a single painting, preserving
				# their depth ratio. Only the horizontal texture window moves.
				var pan := relative.x * layout.pan_margin / (layout.pan_margin + absf(travel.x) * _ridge_rate)
				var region := sprite.region_rect
				region.position.x = 0.5 * (sprite.texture.get_width() - region.size.x) + (relative.x - pan) / sprite.scale.x
				sprite.region_rect = region

func _resize_sprite_plates(layer_index: int, layout: PlateLayout) -> void:
	var sprites: Array = _layer_sprites[layer_index]
	var original: Sprite2D = sprites[0]
	var view := _last_viewport_world_size
	var fit := 1.0
	if _production:
		var reserve := EDGE_PAD + absf(layout.offset.y) + absf(_origin.y * layout.parallax.y)
		fit = maxf(fit, (view.y + 2.0 * reserve) / layout.authored_size.y)
		if not layout.repeat_x or layout.pan_margin > 0.0:
			fit = maxf(fit, (view.x + 2.0 * (EDGE_PAD + layout.pan_margin)) / layout.authored_size.x)
	layout.size = layout.authored_size * fit
	var texture_size := original.texture.get_size()
	var dimensions: Array = _layer_data[layer_index].display_size
	dimensions[0] = layout.size.x
	dimensions[1] = layout.size.y
	var desired_count := 1
	if layout.repeat_x and view.x > 0.0:
		if _production:
			var side_tiles := ceili(0.5 + (view.x + 2.0 * EDGE_PAD) / (2.0 * layout.size.x))
			var span := 2 * side_tiles + 1
			original.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR if layout.mirror else CanvasItem.TEXTURE_REPEAT_ENABLED
			original.region_enabled = true
			original.region_rect = Rect2(-side_tiles * texture_size.x, 0.0, span * texture_size.x, texture_size.y)
			dimensions[0] = span * layout.size.x
		else:
			desired_count = ceili(view.x / layout.size.x) + 2
	while sprites.size() > desired_count:
		var extra: Sprite2D = sprites.pop_back()
		remove_child(extra)
		extra.free()
	while sprites.size() < desired_count:
		var sprite := Sprite2D.new()
		sprite.name = "%s_Plate%d" % [original.name, sprites.size()]
		sprite.texture = original.texture
		sprite.texture_filter = original.texture_filter
		sprite.z_index = original.z_index
		sprite.modulate = original.modulate
		sprite.material = original.material
		sprite.visible = original.visible
		add_child(sprite)
		sprites.append(sprite)
	var plate_scale := layout.size / texture_size
	for sprite: Sprite2D in sprites:
		sprite.scale = plate_scale

func _clear_sprites() -> void:
	_clear_sky_depth()
	for sprites in _layer_sprites:
		for sprite in sprites:
			if is_instance_valid(sprite):
				remove_child(sprite)
				sprite.free()
	_layer_sprites.clear()
	_layer_data.clear()
	_layouts.clear()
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
