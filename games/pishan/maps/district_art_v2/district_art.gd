extends Node2D
## Visual-only adapter for the existing map's set_region/update_camera API.
const PLATES := preload("res://maps/painted_hd_art.gd")
const SUPPORT := preload("res://maps/painted_scene_props.gd")
const EXPLORATION_CAMERA := preload("res://maps/camera_east/east_exploration_camera.gd")
const MANIFEST := "res://assets/map/districts_v2/manifest.json"
const MOTION_SCALE := Vector2(0.65, 0.20)
const PEAK_BLEND := """
shader_type canvas_item;
render_mode blend_premul_alpha;
uniform sampler2D central_peaks : source_color, filter_linear, repeat_disable;
uniform sampler2D east_peaks : source_color, filter_linear, repeat_disable;
uniform sampler2D west_peaks : source_color, filter_linear, repeat_disable;
uniform vec4 central_tint;
uniform vec4 east_tint;
uniform vec4 west_tint;

vec4 paint(vec4 pixel, vec4 tint) {
	return vec4(pixel.rgb * pixel.a, pixel.a) * tint;
}

void fragment() {
	vec2 uv = vec2(1.0 - abs(mod(UV.x, 2.0) - 1.0), UV.y);
	COLOR = paint(texture(central_peaks, uv), central_tint)
		+ paint(texture(east_peaks, uv), east_tint)
		+ paint(texture(west_peaks, uv), west_tint);

}
"""

var active_region := "mountain"
var current_district := ""
var last_error := ""
var manifest_data: Dictionary = {}
var _renderers: Dictionary = {}
var _props: Dictionary = {}
var _scenery: Dictionary = {}
var _weights: Dictionary[String, float] = {}
var _renderer: PLATES
var _mountain_layout: Dictionary = {}
var _far_tints: Dictionary[String, Color] = {}
var _mid_tints: Dictionary[String, Color] = {}
var _peak_blend := ShaderMaterial.new()
var _framing := 1.0
var _last_view := Rect2()
var _last_frame := -1
var scenery_mode:=0
var _phase := 0.0
var _paused := false
var _layer_data: Array[Dictionary]:
	get: return _renderer._layer_data if is_instance_valid(_renderer) else []
var _layer_sprites: Array[Array]:
	get: return _renderer._layer_sprites if is_instance_valid(_renderer) else []

func _ready() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if not parsed is Dictionary or parsed.is_empty():
		last_error = "Missing district manifest"
		push_error(last_error)
		return
	manifest_data = parsed
	var authored_width := float(manifest_data.camera_canvas[0])
	_framing = authored_width / EXPLORATION_CAMERA.exploration_zoom(authored_width) / float(manifest_data.camera_chunk_world[0])
	for layer: Dictionary in _config("foothill").layers:
		_mountain_layout[String(layer.id)] = layer
	var shader := Shader.new()
	shader.code = PEAK_BLEND
	_peak_blend.shader = shader
	set_process(false) # The map drives updates, including while its menus are open.

func set_region(region: String) -> bool:
	if region not in ["mountain", "underworld"]:
		last_error = "Unknown gameplay region: " + region
		return false
	active_region = region
	return true

func district_at(region: String, world_point: Vector2) -> String:
	var source := world_point / float(manifest_data.map_scale)
	for district: Dictionary in manifest_data.districts:
		if String(district.region) != region:
			continue
		var rect: Array = district.source_rect
		if source.x >= rect[0] and source.y >= rect[1] and source.x < rect[2] and source.y < rect[3]:
			return String(district.id)
	return "underworld" if region == "underworld" else "foothill"

func set_paused(value: bool) -> void:
	_paused = value
	for id: String in _renderers:
		var plates: PLATES = _renderers[id]
		plates.set_paused(value)

func update_camera(center: Vector2, viewport_world_size: Vector2) -> void:
	if manifest_data.is_empty() or viewport_world_size.x <= 0.0 or viewport_world_size.y <= 0.0:
		return
	var map := get_parent()
	var player: Node2D = map.get("player") as Node2D if map != null else null
	var point: Vector2 = player.global_position if is_instance_valid(player) else center
	var held := _paused or (is_instance_valid(player) and bool(player.get("controls_frozen")))
	var view := Rect2(center - viewport_world_size * 0.5, viewport_world_size)
	var cut := current_district.is_empty() or _renderer.active_region != active_region or not _last_view.intersects(view)
	var selected := _select_district(point, held, cut)
	var changed := selected != current_district
	if changed:
		if not _ensure_district(selected):
			return
		if is_instance_valid(_renderer):
			_renderer.set_plates_visible(false)
		current_district = selected
		_renderer = _renderers[selected]
		_renderer.set_plates_visible(true)
	_last_view = view
	var elapsed := 0.0
	var frame := Engine.get_process_frames()
	if _last_frame != frame:
		_last_frame = frame
		if not held:
			elapsed = clampf(get_process_delta_time(), 0.0, 0.1)
			_phase += elapsed * float([1.0,0.34,0.0][scenery_mode])
	var redraw := changed or cut
	if cut:
		for id: String in _weights:
			_weights[id] = 1.0 if id == selected else 0.0
	elif _weights[selected] < 1.0 and elapsed > 0.0:
		_advance_blend(elapsed)
		redraw = true
	for id: String in _renderers:
		var weight: float = _weights[id]
		var plates: PLATES = _renderers[id]
		if redraw:
			plates.visible = weight > 0.0 or id == selected
			var decor: Node2D = _props[id]
			decor.visible = weight > 0.0
			decor.modulate.a = weight
			for sprite: Sprite2D in _scenery[id]:
				sprite.modulate.a = weight
		if plates.visible:
			plates.update_camera(center, viewport_world_size)
			if plates.has_sky_depth():
				plates._sky_depth.set_district_frame(_phase, weight)
	if redraw and active_region == "mountain":
		_compose_mountain()

func _select_district(point: Vector2, held: bool, cut: bool) -> String:
	if held and not cut:
		return current_district
	var selected := district_at(active_region, point)
	if cut or selected == current_district or _priority(selected) <= _priority(current_district):
		return selected
	var bounds: Array = _config(current_district).source_rect
	var margin := float(manifest_data.hysteresis_source_px)
	var source := point / float(manifest_data.map_scale)
	if source.x > float(bounds[0]) - margin and source.x < float(bounds[2]) + margin \
			and source.y > float(bounds[1]) - margin and source.y < float(bounds[3]) + margin:
		return current_district
	return selected

func _advance_blend(elapsed: float) -> void:
	var previous: float = _weights[current_district]
	var step := elapsed / maxf(0.001, float(manifest_data.transition_seconds))
	var next_weight := minf(1.0, previous + step)
	var fraction := (1.0 - next_weight) / (1.0 - previous)
	for id: String in _weights:
		if id != current_district:
			_weights[id] *= fraction
	_weights[current_district] = next_weight

func _weighted_tint(tint: Color, weight: float) -> Color:
	var alpha := tint.a * weight
	return Color(tint.r * alpha, tint.g * alpha, tint.b * alpha, alpha)

func _compose_mountain() -> void:
	if _weights[current_district] >= 1.0:
		_renderer.set_layer_style("far", _far_tints[current_district])
		_renderer.set_layer_style("mid", _mid_tints[current_district])
		return
	var central := Color(0.0, 0.0, 0.0, 0.0)
	var east := central
	var west := central
	var middle := central
	for id: String in _far_tints:
		var weight: float = _weights[id]
		if weight <= 0.0:
			continue
		var far := _weighted_tint(_far_tints[id], weight)
		match id:
			"east": east = far
			"west": west = far
			_: central += far
		middle += _weighted_tint(_mid_tints[id], weight)
	_peak_blend.set_shader_parameter(&"central_tint", central)
	_peak_blend.set_shader_parameter(&"east_tint", east)
	_peak_blend.set_shader_parameter(&"west_tint", west)
	_renderer.set_layer_style("far", Color.WHITE, _peak_blend)
	if middle.a > 0.0:
		middle = Color(middle.r / middle.a, middle.g / middle.a, middle.b / middle.a, middle.a)
	_renderer.set_layer_style("mid", middle)

func get_layer_metrics(id: String) -> Dictionary:
	return _renderer.get_layer_metrics(id) if is_instance_valid(_renderer) else {}

func _config(id: String) -> Dictionary:
	for config: Dictionary in manifest_data.districts:
		if String(config.id) == id:
			return config
	return {}

func _priority(id: String) -> int:
	for index in manifest_data.districts.size():
		if String(manifest_data.districts[index].id) == id:
			return index
	return manifest_data.districts.size()

func _district_layers(config: Dictionary) -> Array:
	var layers: Array = config.layers.duplicate(true)
	for layer: Dictionary in layers:
		var layout: Dictionary = _mountain_layout[String(layer.id)] if config.region == "mountain" else layer
		layer.parallax = [float(layout.parallax[0]) * MOTION_SCALE.x, float(layout.parallax[1]) * MOTION_SCALE.y]
		layer.offset = [float(layout.offset[0]) * _framing, float(layout.offset[1]) * _framing]
		layer.display_size = [float(layout.display_size[0]) * _framing, float(layout.display_size[1]) * _framing]
		layer.anchor = layout.anchor
		if config.region == "mountain" and String(layer.id) in ["far","mid"]:
			layer.tint[3] = 1.0
			# Prevent vertical camera travel from carrying the base of the mountains into the sky.
			layer.parallax[1] = 0.0
			if String(layer.id) == "far":
				layer.offset[1] = 35.0 * _framing
		layer.repeat_x = layout.repeat_x
		layer.repeat_mode = layout.repeat_mode
	return layers

func _register_mountain(id: String, plates: PLATES) -> void:
	for index in plates._layer_data.size():
		var sprite: Sprite2D = plates._layer_sprites[index][0]
		match String(plates._layer_data[index].id):
			"far":
				_far_tints[id] = sprite.modulate
				match id:
					"east": _peak_blend.set_shader_parameter(&"east_peaks", sprite.texture)
					"west": _peak_blend.set_shader_parameter(&"west_peaks", sprite.texture)
					_: _peak_blend.set_shader_parameter(&"central_peaks", sprite.texture)
			"mid":
				_mid_tints[id] = sprite.modulate

func _ensure_district(id: String) -> bool:
	if _renderers.has(id):
		return true
	var config := _config(id)
	if config.is_empty():
		return false
	var plates := PLATES.new()
	plates.manifest_path = ""
	plates.name = "District_" + id
	add_child(plates)
	var layers := _district_layers(config)
	var region := String(config.region)
	plates.set_paused(_paused)
	if not plates.configure_manifest({"regions": {"mountain": layers, "underworld": layers}}) or not plates.set_region(region):
		last_error = plates.last_error
		plates.queue_free()
		return false
	if region == "mountain":
		_register_mountain(id, plates)
	_renderers[id] = plates
	_weights[id] = 0.0
	var decor := Node2D.new()
	decor.name = "Decor_" + id
	add_child(decor)
	_props[id] = decor
	var scenery: Array[Sprite2D] = []
	_scenery[id] = scenery
	var map := get_parent()
	# Anchor local scenery in world space so the opening stays behind the bow
	# during camera movement and crops naturally at narrower aspect ratios.
	for placement: Dictionary in config.get("scenery", []):
		if placement.id == "east_bow_pass":
			continue # This cut-out repeats the mountains at gameplay depth.
		var sprite := Sprite2D.new()
		sprite.name = String(placement.id)
		sprite.texture = load(String(placement.image))
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.centered = false
		sprite.position = map.landmark_position(String(placement.anchor)) + Vector2(float(placement.offset[0]), float(placement.offset[1]))
		sprite.scale = Vector2.ONE * float(placement.width_world) / float(sprite.texture.get_width())
		sprite.z_index = int(placement.z)
		plates.add_child(sprite)
		scenery.append(sprite)
	for placement: Dictionary in config.get("props", []):
		var anchor: Vector2 = map.landmark_position(String(placement.anchor))
		var target := anchor + Vector2(float(placement.offset[0]), float(placement.offset[1]))
		var support := SUPPORT.sample_support_surface(map.map_data, region, target.x, anchor.y, 250.0)
		if support.is_empty():
			push_warning("District decor has no support: " + String(placement.id))
			continue
		var sprite := Sprite2D.new()
		sprite.name = String(placement.id)
		sprite.texture = load(String(placement.image))
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var height := float(placement.height_world)
		sprite.scale = Vector2.ONE * height / float(sprite.texture.get_height())
		sprite.position = Vector2(target.x, float(support.y)-height*0.5)
		# Keep the centre support anchor. Seat the painted downhill edge in the slope.
		var embed := float(placement.get("base_embed_world", 0.0))
		sprite.offset.y = embed / sprite.scale.y
		sprite.set_meta("base_embed_world", embed)
		sprite.z_index = int(placement.get("z", -1))
		sprite.set_meta("support_surface_id", support.surface_id)
		sprite.set_meta("support_y_world", support.y)
		sprite.set_meta("occlusion_policy", "behind_actor")
		if sprite.name == &"summit_incense":
			var ledge:=preload("res://maps/terrain_v2/ridge_prop.gd")
			var k:=sprite.scale.y
			var base:=ledge.foot(sprite,Vector2(-6.0,height*0.5-5.0)/k,97.0/k,52.0/k,Color("bac5d5"))
			base.show_behind_parent=true
		decor.add_child(sprite)
	return true
