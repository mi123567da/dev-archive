extends SceneTree

const PROPS_SCRIPT := preload("res://maps/painted_scene_props.gd")
const DATA_PATH := "res://data/painted_scene_props.json"
const MAP_DATA_PATH := "res://data/painted_collision.json"

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var synthetic := _make_sloped_multisegment_fixture(config)
	var synthetic_parent := Node2D.new()
	root.add_child(synthetic_parent)
	var synthetic_layer: Node2D = PROPS_SCRIPT.new()
	synthetic_layer.configure(synthetic_parent, synthetic.landmarks, synthetic.map_data, synthetic.trial_entry)
	await process_frame
	_check(synthetic_layer.placement_count == config.placements.size(), "synthetic curved routes support all configured props")
	_check(synthetic_layer.skipped_placements.is_empty(), "synthetic route placements are not left floating or silently dropped")
	_check(synthetic_layer.z_index == config.z_index, "layer uses configured background depth")
	_check(synthetic_layer.get_meta("map_landmark_surfaces").get("bow", "") == "anchor_bow", "landmark surface metadata is read")
	var synthetic_sprites := _sprites_by_name(synthetic_layer)
	for placement in config.placements:
		var id := String(placement.id)
		if not synthetic_sprites.has(id):
			_check(false, "%s instantiated on synthetic route" % id)
			continue
		var sprite: Sprite2D = synthetic_sprites[id]
		var support_id := String(sprite.get_meta("support_surface_id", ""))
		var support_x := float(sprite.get_meta("support_x_world", -INF))
		var support_y := _manual_surface_y(synthetic.map_data, support_id, support_x)
		var foot_y := sprite.position.y + sprite.texture.get_height() * sprite.scale.y * 0.5
		_check(not is_inf(support_y) and absf(foot_y - support_y - float(placement.get("base_embed_world", 0.0))) < 0.01, "%s sprite foot matches interpolated support on %s" % [id, support_id])
		_check(sprite.get_child_count() == 0, "%s adds no collision geometry" % id)
		_check(sprite.texture != null, "%s texture loaded" % id)
		var height := sprite.texture.get_height() * sprite.scale.y
		_check(is_equal_approx(height, float(placement.height_world)), "%s uses character-relative display height" % id)
	_check(absf(float(synthetic_sprites["bow_incense"].get_meta("support_y_world")) - 210.0) < 0.01, "bow incense follows a multi-segment slope rather than landmark y")
	_check(bool(synthetic_sprites["summit_shrine"].get_meta("used_anchor_fallback")), "unsupported summit side offset falls back to landmark x")
	_check(absf(float(synthetic_sprites["summit_shrine"].get_meta("support_x_world")) - synthetic.landmarks.summit.x) < 0.01, "summit fallback is grounded at landmark x")
	_check(PROPS_SCRIPT.sample_support_surface(synthetic.map_data, "mountain", 900000.0, 100.0).is_empty(), "unsupported distant x yields no false support")

	var source_map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAP_DATA_PATH))
	var source_scale := float(source_map.get("scale", 1.0))
	var source_landmarks := {}
	for key in source_map.get("landmarks", {}):
		var point: Array = source_map.landmarks[key].pos
		source_landmarks[String(key)] = Vector2(float(point[0]), float(point[1])) * source_scale
	var real_parent := Node2D.new()
	root.add_child(real_parent)
	var real_layer: Node2D = PROPS_SCRIPT.new()
	var real_entry: Vector2 = source_landmarks.spawn + Vector2(-260.0, 0.0)
	real_layer.configure(real_parent, source_landmarks, source_map, real_entry)
	await process_frame
	_check(real_layer.placement_count == config.placements.size(), "current map supports all configured decor placements")
	var mist := real_layer.get_node_or_null("FoothillSilverMist") as Sprite2D
	_check(mist != null and mist.z_index < 0 and mist.get_child_count() == 0, "foothill mist is a background sprite without collision")
	_check(real_layer.skipped_placements.is_empty(), "current map placements all resolve to repair surfaces")
	for child in real_layer.get_children():
		if not child is Sprite2D or child.name == &"FoothillSilverMist":
			continue
		var sprite: Sprite2D = child
		var sample := PROPS_SCRIPT.sample_support_surface(source_map, _region_for_anchor(source_map, String(sprite.name)), float(sprite.get_meta("support_x_world")), source_landmarks.get("spawn", Vector2.ZERO).y if String(sprite.name) == "trial_entry_shrine" else _anchor_y_for_sprite(config, String(sprite.name), source_landmarks, real_entry))
		_check(not sample.is_empty(), "%s has a source-map repair surface" % sprite.name)
		if sample.is_empty():
			continue
		var foot_y := sprite.position.y + sprite.texture.get_height() * sprite.scale.y * 0.5
		_check(absf(foot_y - float(sample.y) - float(sprite.get_meta("base_embed_world"))) < 0.01, "%s foot lands on actual source-map slope" % sprite.name)

	for asset_key in config.assets:
		var asset: Dictionary = config.assets[asset_key]
		var path := String(asset.path).trim_prefix("res://")
		var bytes := FileAccess.get_file_as_bytes(path)
		var hashing := HashingContext.new()
		hashing.start(HashingContext.HASH_SHA256)
		hashing.update(bytes)
		_check(hashing.finish().hex_encode() == String(asset.sha256), "%s source asset hash matches extraction metadata" % path)
		var image := Image.load_from_file(path)
		_check(image != null and image.get_format() == Image.FORMAT_RGBA8, "%s retains alpha channel" % path)
		if image != null:
			var expected_size := Vector2i(int(asset.native_size_px[0]), int(asset.native_size_px[1]))
			_check(image.get_size() == expected_size, "%s dimensions match extraction metadata" % path)
			_check(image.get_pixel(0, 0).a == 0.0, "%s canvas corner is transparent" % path)
			var max_edge_alpha := 0.0
			for x in image.get_width():
				max_edge_alpha = maxf(max_edge_alpha, maxf(image.get_pixel(x, 0).a, image.get_pixel(x, image.get_height() - 1).a))
			for y in image.get_height():
				max_edge_alpha = maxf(max_edge_alpha, maxf(image.get_pixel(0, y).a, image.get_pixel(image.get_width() - 1, y).a))
			_check(max_edge_alpha <= 6.0 / 255.0, "%s canvas-edge alpha fringe stays at or below 6/255" % path)
	if failures == 0:
		print("PASS: scene props load, follow curved supports, preserve alpha, and add no collision")
	else:
		push_error("FAIL: %d scene props checks failed" % failures)
	quit(0 if failures == 0 else 1)

func _make_sloped_multisegment_fixture(config: Dictionary) -> Dictionary:
	var landmarks := {
		"spawn": Vector2(16000, 6000), "bow": Vector2(1000, 200),
		"forge": Vector2(4000, 2000), "soul": Vector2(7000, 3000),
		"summit": Vector2(10000, 4000), "mother_mid": Vector2(13000, 5000)
	}
	var trial_entry: Vector2 = landmarks.spawn + Vector2(-260, 0)
	var map_landmarks := {}
	var solids: Array[Dictionary] = []
	var supported_centers := {}
	for placement in config.placements:
		var anchor_key := "spawn" if placement.anchor_key == "trial_entry" else String(placement.anchor_key)
		var anchor: Vector2 = landmarks[anchor_key]
		var region := "underworld" if anchor_key == "soul" else "mountain"
		var surface_id := "anchor_" + anchor_key
		map_landmarks[anchor_key] = {"pos": [anchor.x, anchor.y], "surface_id": surface_id}
		if not _contains_solid(solids, surface_id):
			solids.append({"id": surface_id, "region": region, "surface": []})
		var point := trial_entry if placement.anchor_key == "trial_entry" else anchor
		var target_x := point.x + float(placement.offset_world[0])
		if placement.id == "summit_shrine":
			supported_centers[placement.id] = anchor.x
			solids.append({"id": "repair_summit_curve", "region": region, "surface": [[anchor.x - 50, anchor.y + 10], [anchor.x + 50, anchor.y - 10]]})
		else:
			supported_centers[placement.id] = target_x
			# A four-point polyline makes the center's support come from a real
			# interpolated segment rather than a horizontal landmark-height guess.
			solids.append({"id": "repair_curve_" + String(placement.id), "region": region, "surface": [[target_x - 300, anchor.y + 70], [target_x - 100, anchor.y + 30], [target_x + 100, anchor.y - 10], [target_x + 300, anchor.y - 50]]})
			# Competing elevated surface verifies closest-to-landmark-y selection.
			solids.append({"id": "repair_distractor_" + String(placement.id), "region": region, "surface": [[target_x - 20, anchor.y + 180], [target_x + 20, anchor.y + 180]]})
	return {"landmarks": landmarks, "trial_entry": trial_entry, "map_data": {"scale": 1.0, "landmarks": map_landmarks, "solids": solids}, "supported_centers": supported_centers}

func _contains_solid(solids: Array[Dictionary], id: String) -> bool:
	for solid in solids:
		if String(solid.id) == id:
			return true
	return false

func _sprites_by_name(layer: Node2D) -> Dictionary:
	var sprites := {}
	for child in layer.get_children():
		if child.name == &"FoothillSilverMist":
			continue
		if child is Sprite2D:
			sprites[String(child.name)] = child
		else:
			_check(false, "scene props contains only Sprite2D visuals")
	return sprites

func _manual_surface_y(map_data: Dictionary, surface_id: String, world_x: float) -> float:
	var scale_factor := float(map_data.get("scale", 1.0))
	for solid in map_data.get("solids", []):
		if String(solid.id) != surface_id:
			continue
		for index in range(solid.surface.size() - 1):
			var a: Array = solid.surface[index]
			var b: Array = solid.surface[index + 1]
			var ax := float(a[0]) * scale_factor
			var ay := float(a[1]) * scale_factor
			var bx := float(b[0]) * scale_factor
			var by := float(b[1]) * scale_factor
			if absf(bx - ax) < 0.0001 or world_x < minf(ax, bx) - 0.001 or world_x > maxf(ax, bx) + 0.001:
				continue
			return lerpf(ay, by, clampf((world_x - ax) / (bx - ax), 0.0, 1.0))
	return INF

func _region_for_anchor(map_data: Dictionary, placement_id: String) -> String:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var placement: Dictionary = {}
	for candidate in config.placements:
		if String(candidate.id) == placement_id:
			placement = candidate
			break
	var anchor_key := "spawn" if placement.get("anchor_key", "") == "trial_entry" else String(placement.get("anchor_key", ""))
	var surface_id := String(map_data.landmarks[anchor_key].surface_id)
	for solid in map_data.solids:
		if String(solid.id) == surface_id:
			return String(solid.region)
	return ""

func _anchor_y_for_sprite(config: Dictionary, placement_id: String, landmarks: Dictionary, entry: Vector2) -> float:
	for placement in config.placements:
		if String(placement.id) == placement_id:
			return entry.y if placement.anchor_key == "trial_entry" else landmarks[String(placement.anchor_key)].y
	return 0.0

func _check(condition: bool, detail: String) -> void:
	if condition:
		print("PASS: " + detail)
	else:
		failures += 1
		push_error("FAIL: " + detail)
