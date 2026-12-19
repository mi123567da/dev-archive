extends Node2D
## Visual-only adapter for the existing map's set_region/update_camera API.
const PLATES := preload("res://maps/painted_hd_art.gd")
const SUPPORT := preload("res://maps/painted_scene_props.gd")
const MANIFEST := "res://assets/map/districts_v2/manifest.json"
var active_region := "mountain"
var current_district := ""
var last_error := ""
var manifest_data: Dictionary = {}
var _renderers: Dictionary = {}
var _props: Dictionary = {}
var _weights: Dictionary = {}
var _renderer: Node2D
var _mountain_sky_backing: Sprite2D
var _layer_data: Array[Dictionary]:
	get: return _renderer._layer_data if is_instance_valid(_renderer) else []
var _layer_sprites: Array[Array]:
	get: return _renderer._layer_sprites if is_instance_valid(_renderer) else []

func _ready() -> void:
	manifest_data = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if manifest_data.is_empty():
		last_error = "Missing district manifest"
		push_error(last_error)
		return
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

func update_camera(center: Vector2, viewport_world_size: Vector2) -> void:
	if manifest_data.is_empty():
		return
	var map := get_parent()
	var player: Node2D = map.get("player")
	var point: Vector2 = player.global_position if is_instance_valid(player) else center
	var selected := district_at(active_region, point)
	# Preserve the last district inside a small border band to prevent edge flicker.
	if not current_district.is_empty() and selected != current_district and _priority(selected) > _priority(current_district):
		var old: Dictionary = _config(current_district)
		var r: Array = old.source_rect
		var margin := float(manifest_data.hysteresis_source_px)
		var p := point / float(manifest_data.map_scale)
		if String(old.region) == active_region and p.x > float(r[0])-margin and p.x < float(r[2])+margin and p.y > float(r[1])-margin and p.y < float(r[3])+margin:
			selected = current_district
	var region_changed := not current_district.is_empty() and String(_config(current_district).region) != active_region
	if selected != current_district:
		if not _ensure_district(selected):
			return
		if current_district.is_empty() or region_changed:
			for key in _weights:
				_weights[key] = 0.0
			_weights[selected] = 1.0
		current_district = selected
		_renderer = _renderers[selected]
	# Menus freeze the blend clock while camera and portal updates still run.
	var step := 0.0
	if not is_instance_valid(player) or not bool(player.get("controls_frozen")):
		step = clampf(get_process_delta_time(), 0.0, 0.1) / float(manifest_data.transition_seconds)
	var blending := false
	for id: String in _renderers:
		var weight := move_toward(float(_weights[id]), 1.0 if id == current_district else 0.0, step)
		_weights[id] = weight
		var plates: Node2D = _renderers[id]
		plates.modulate.a = weight
		plates.visible = weight > 0.0
		if plates.visible:
			blending = blending or id != current_district
			plates.update_camera(center, viewport_world_size)
			if region_changed:
				# A portal can move the camera again after the map's process callback.
				_finish_region_switch.call_deferred(plates, center, viewport_world_size)
		var decor: Node2D = _props[id]
		decor.visible = plates.visible
		decor.modulate.a = weight
	_update_mountain_sky(blending and active_region == "mountain")

func _finish_region_switch(plates: Node2D, previous_center: Vector2, viewport_world_size: Vector2) -> void:
	if plates != _renderer or not plates.visible:
		return
	var view := get_viewport()
	var center := view.get_canvas_transform().affine_inverse() * view.get_visible_rect().get_center()
	if not center.is_equal_approx(previous_center):
		plates.update_camera(center, viewport_world_size)

func _update_mountain_sky(blending: bool) -> void:
	if not blending:
		if is_instance_valid(_mountain_sky_backing):
			_mountain_sky_backing.hide()
		return
	# Mountain districts share this opaque plate. Keep it behind both alpha
	# blends so a dip in their combined opacity cannot expose the clear color.
	var sky: Sprite2D = _renderer._layer_sprites[0][0]
	if not is_instance_valid(_mountain_sky_backing):
		_mountain_sky_backing = Sprite2D.new()
		_mountain_sky_backing.name = "MountainSkyBacking"
		add_child(_mountain_sky_backing)
	_mountain_sky_backing.texture = sky.texture
	_mountain_sky_backing.z_index = sky.z_index - 1
	_mountain_sky_backing.transform = sky.transform
	_mountain_sky_backing.show()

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
	var layers: Array = config.layers
	if not plates.configure_manifest({"regions": {"mountain": layers, "underworld": layers}}) or not plates.set_region("mountain"):
		last_error = plates.last_error
		plates.queue_free()
		return false
	_renderers[id] = plates
	_weights[id] = 0.0
	var decor := Node2D.new()
	decor.name = "Decor_" + id
	add_child(decor)
	_props[id] = decor
	var map := get_parent()
	# Anchor local scenery in world space so the opening stays behind the bow
	# during camera movement and crops naturally at narrower aspect ratios.
	for placement: Dictionary in config.get("scenery", []):
		var sprite := Sprite2D.new()
		sprite.name = String(placement.id)
		sprite.texture = load(String(placement.image))
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.centered = false
		sprite.position = map.landmark_position(String(placement.anchor)) + Vector2(float(placement.offset[0]), float(placement.offset[1]))
		sprite.scale = Vector2.ONE * float(placement.width_world) / float(sprite.texture.get_width())
		sprite.z_index = int(placement.z)
		plates.add_child(sprite)
	for placement: Dictionary in config.get("props", []):
		var anchor: Vector2 = map.landmark_position(String(placement.anchor))
		var target := anchor + Vector2(float(placement.offset[0]), float(placement.offset[1]))
		var region := String(config.region)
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
		sprite.z_index = int(placement.get("z", -1))
		sprite.set_meta("support_surface_id", support.surface_id)
		sprite.set_meta("support_y_world", support.y)
		sprite.set_meta("occlusion_policy", "behind_actor")
		decor.add_child(sprite)
	return true
