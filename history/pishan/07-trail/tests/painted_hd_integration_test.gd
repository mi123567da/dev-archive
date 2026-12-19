extends SceneTree

const MAP_SCENE := preload("res://maps/painted_map.tscn")
const MANIFEST_PATH := "res://assets/map/huashan-hd/manifest.json"
const OLD_REFERENCE_PATH := "res://assets/map/painted-reference/huashan_reference.png"

var checks := 0
var failures := 0
var map: Node2D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	map = MAP_SCENE.instantiate()
	root.add_child(map)
	await _frames(3)
	_check(map.map_sprite != null and not map.map_sprite.visible, "large original map image is hidden during play")
	_check(map.map_sprite.texture.resource_path == OLD_REFERENCE_PATH and not map.map_sprite.texture.resource_path.contains("stage-reference"), "hidden original-image texture remains the authoritative overview reference")
	map.set_map_open(true)
	await process_frame
	var overview_image := map.overview.get_child(0) as Sprite2D
	_check(map.overview_panel.visible and overview_image != null and overview_image.texture == map.map_sprite.texture, "opening the overview still shows the original map reference image")
	map.set_map_open(false)

	_check(FileAccess.file_exists(MANIFEST_PATH), "HD regional manifest exists at the configured runtime path")
	if not FileAccess.file_exists(MANIFEST_PATH):
		_finish()
		return
	var manifest := JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH)) as Dictionary
	_check(manifest != null and manifest.has("regions"), "runtime art manager has a valid parsed regional manifest")
	if manifest == null or not manifest.has("regions"):
		_finish()
		return

	var original_visible_pixels: float = float(get_root().size.x) / float(map.map_scale)
	var viewport_world_size: Vector2 = map.get_viewport_rect().size / map.camera.zoom
	for region in ["mountain", "underworld"]:
		var manifest_layers: Array = manifest.regions.get(region, [])
		_check(manifest_layers.size() >= 2, "%s provides at least two separate scenic layers" % region)
		_check(map.hd_art.set_region(region), "%s HD layer set activates through the map connection" % region)
		map.active_region = region
		var layer_ids: Array[String] = []
		for layer in manifest_layers:
			var image_path := String(layer.get("image", ""))
			_check(image_path.begins_with("res://assets/map/huashan-hd/") and not image_path.contains("stage-reference"), "%s layer '%s' references generated HD art rather than the stage composite" % [region, String(layer.get("id", "?"))])
			_check(ResourceLoader.exists(image_path), "%s layer '%s' image resource exists" % [region, String(layer.get("id", "?"))])
			layer_ids.append(String(layer.get("id", "")))

		var center := Vector2(2800, 520)
		for camera_position in [center, center + Vector2(6000, 2200), center + Vector2(12000, 7200)]:
			map.hd_art.update_camera(camera_position, viewport_world_size)
			for layer_id in layer_ids:
				var metrics: Dictionary = map.hd_art.get_layer_metrics(layer_id)
				_check(not metrics.is_empty(), "%s layer '%s' exposes measurable runtime dimensions" % [region, layer_id])
				if metrics.is_empty():
					continue
				_check(metrics.native_pixels_visible.x > original_visible_pixels, "%s layer '%s' exposes more native pixels than the scaled original map" % [region, layer_id])
				_check(metrics.vertical_coverage, "%s layer '%s' is tall enough for the current camera view" % [region, layer_id])
				var display_size: Vector2 = metrics.display_size
				var vertical_margin := maxf(0.0, (display_size.y - viewport_world_size.y) * 0.5)
				_check(absf(float(metrics.vertical_center_offset)) <= vertical_margin + 0.01, "%s layer '%s' vertical parallax remains inside its coverage margin" % [region, layer_id])
				_check(_covers_camera_width(map.hd_art, layer_id, camera_position.x, viewport_world_size.x), "%s layer '%s' repeated plates cover the camera width without gaps" % [region, layer_id])
		_check(map.hd_art.active_region == region, "%s scenic layers replace the previous region" % region)

	map.active_region = "mountain"
	map.hd_art.set_region("mountain")
	_check_terrain_skins("sealed")
	map.central_split.set_open(true)
	map._refresh_split_geometry()
	await _frames(2)
	_check_terrain_skins("open", true)
	map.central_split.set_open(false)
	map._refresh_split_geometry()
	await _frames(2)
	_check_terrain_skins("resealed")

	var props := map.scene_props as Node2D
	_check(props != null and props.get_child_count() > 0, "decorative props are visible as a separate art layer")
	_check(props.find_children("*", "CollisionObject2D", true, false).is_empty(), "decorative props add no collision objects")
	for child in props.get_children():
		_check(child is Sprite2D, "decorative prop '%s' is visual-only" % child.name)

	_finish()

func _check_terrain_skins(state: String, expect_open := false) -> void:
	var split: Node2D = map.central_split
	var open_skins := {}
	for item in split.open_art:
		if item is Polygon2D and item.get_parent() == map and item.name.begins_with("TerrainSkin_split_"):
			open_skins[item] = _world_outline(item, item.polygon, item.offset)
	var checked := 0
	var matched := 0
	var active := 0
	var open_variants := 0
	for solid in map.map_data.get("solids", []):
		var solid_id := String(solid.id)
		if solid_id.begins_with("repair_"):
			continue
		var body: StaticBody2D = map.bodies.get(solid_id)
		if body == null:
			printerr("%s: missing terrain body %s" % [state, solid_id])
			checked += 1
			continue
		for collision in body.get_children():
			if collision is not CollisionPolygon2D:
				continue
			checked += 1
			active += int(not collision.disabled)
			var index: int = collision.get_index()
			var outline := _world_outline(collision, collision.polygon)
			var skin := map.get_node_or_null("TerrainSkin_%s_%d" % [solid_id, index]) as Polygon2D
			var is_open_piece: bool = collision in split.open_shapes
			var is_closed_piece: bool = collision in split.closed_shapes
			if is_open_piece:
				# Open skins use the split's art sequence, not the body's child index.
				skin = null
				open_variants += 1
				var prefix := "TerrainSkin_split_%s_" % solid_id
				for candidate: Polygon2D in open_skins:
					if candidate.name.begins_with(prefix) and _same_polygon(open_skins[candidate], outline):
						skin = candidate
						break
				if skin != null:
					open_skins.erase(skin)
			var should_be_active := expect_open if is_open_piece else not (is_closed_piece and expect_open)
			if skin != null and skin.texture != null and skin.is_visible_in_tree() == should_be_active \
					and collision.disabled == not should_be_active \
					and _same_polygon(_world_outline(skin, skin.polygon, skin.offset), outline):
				matched += 1
			else:
				printerr("%s: terrain %s child %d (%s) has no matching textured skin in the expected state" % [state, solid_id, index, collision.name])
	_check(checked > 0 and open_variants > 0 and matched == checked and open_skins.is_empty(),
		"%s terrain outlines and visibility (%d/%d, active=%d, open variants=%d, unmatched open skins=%d)"
		% [state, matched, checked, active, open_variants, open_skins.size()])

func _world_outline(item: Node2D, points: PackedVector2Array, offset := Vector2.ZERO) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for point in points:
		outline.append(item.to_global(point + offset))
	return outline

func _covers_camera_width(art: Node2D, layer_id: String, center_x: float, viewport_width: float) -> bool:
	var layer_index := -1
	for index in range(art._layer_data.size()):
		if String(art._layer_data[index].id) == layer_id:
			layer_index = index
			break
	if layer_index < 0:
		return false
	var config: Dictionary = art._layer_data[layer_index]
	var display_width := Vector2(config.display_size[0], config.display_size[1]).x
	var sprites: Array = art._layer_sprites[layer_index]
	var intervals: Array[Vector2] = []
	for sprite in sprites:
		var sprite_x: float = art.to_global(sprite.position).x
		intervals.append(Vector2(sprite_x - display_width * 0.5, sprite_x + display_width * 0.5))
	intervals.sort_custom(func(left: Vector2, right: Vector2): return left.x < right.x)
	var cursor := center_x - viewport_width * 0.5
	var right_edge := center_x + viewport_width * 0.5
	for interval in intervals:
		if interval.y < cursor - 0.01:
			continue
		if interval.x > cursor + 0.01:
			return false
		cursor = maxf(cursor, interval.y)
		if cursor >= right_edge - 0.01:
			return true
	return false

func _same_polygon(left: PackedVector2Array, right: PackedVector2Array) -> bool:
	if left.size() != right.size():
		return false
	for index in range(left.size()):
		if left[index].distance_to(right[index]) > 0.001:
			return false
	return true

func _frames(count: int) -> void:
	for index in range(count):
		await physics_frame
		await process_frame

func _finish() -> void:
	print("PAINTED_HD_INTEGRATION checks=%d failures=%d" % [checks, failures])
	if is_instance_valid(map):
		map.queue_free()
		await process_frame
	quit(1 if failures else 0)

func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		printerr("FAIL: " + description)
