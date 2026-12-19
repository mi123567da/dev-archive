extends Node2D
class_name PaintedSceneProps
## Small static decor layer. It owns Sprite2D visuals only; it never adds collision.

const DATA_PATH := "res://data/painted_scene_props.json"

var last_error := ""
var placement_count := 0
var skipped_placements: Array[String] = []

## Attach this layer after the map background and before the player.
## landmarks and trial_entry use the map's world-coordinate system; map_data is
## consulted for landmark surface metadata when available.
func configure(parent: Node2D, landmarks: Dictionary, map_data: Dictionary, trial_entry: Vector2) -> void:
	if parent == null:
		_fail("parent must be a Node2D")
		return
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		_fail("cannot read %s" % DATA_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		_fail("scene-props JSON must contain an object")
		return
	var config: Dictionary = parsed
	var assets: Dictionary = config.get("assets", {})
	var placements: Array = config.get("placements", [])
	var support_config: Dictionary = config.get("support_sampling", {})
	var max_support_distance := float(support_config.get("max_vertical_distance_world", 250.0))
	name = "PaintedSceneProps"
	z_index = int(config.get("z_index", 0))
	for placement_value in placements:
		if not placement_value is Dictionary:
			_fail("each placement must be an object")
			continue
		var placement: Dictionary = placement_value
		var asset_key := String(placement.get("asset", ""))
		if not assets.has(asset_key):
			_fail("unknown asset '%s'" % asset_key)
			continue
		var anchor_key := String(placement.get("anchor_key", ""))
		var anchor_position: Vector2
		if anchor_key == "trial_entry":
			anchor_position = trial_entry
		elif landmarks.has(anchor_key):
			anchor_position = _as_vector2(landmarks[anchor_key])
		else:
			_fail("missing anchor '%s'" % anchor_key)
			continue
		var map_anchor_key := "spawn" if anchor_key == "trial_entry" else anchor_key
		var map_landmarks: Dictionary = map_data.get("landmarks", {})
		var map_anchor: Dictionary = map_landmarks.get(map_anchor_key, {})
		var support_region := _landmark_region(map_data, map_anchor)
		if support_region.is_empty():
			_skip_placement(placement, "no region metadata for anchor '%s'" % map_anchor_key)
			continue
		var asset: Dictionary = assets[asset_key]
		var texture := load(String(asset.get("path", ""))) as Texture2D
		if texture == null:
			_fail("could not load texture for '%s'" % asset_key)
			continue
		var height := float(placement.get("height_world", 0.0))
		if height < 96.0 or height > 240.0:
			_fail("placement '%s' height must be 96..240 world units" % String(placement.get("id", "")))
			continue
		var offset := _as_vector2(placement.get("offset_world", [0.0, 0.0]))
		var target_position := anchor_position + offset
		var support := sample_support_surface(map_data, support_region, target_position.x, anchor_position.y, max_support_distance)
		var used_anchor_fallback := false
		if support.is_empty():
			target_position.x = anchor_position.x
			support = sample_support_surface(map_data, support_region, target_position.x, anchor_position.y, max_support_distance)
			used_anchor_fallback = true
		if support.is_empty():
			_skip_placement(placement, "no nearby repair surface in region '%s'" % support_region)
			continue
		var sprite := Sprite2D.new()
		sprite.name = String(placement.get("id", asset_key))
		sprite.texture = texture
		sprite.centered = true
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var scale_factor := height / float(texture.get_height())
		sprite.scale = Vector2.ONE * scale_factor
		sprite.position = Vector2(target_position.x, float(support.y) - height * 0.5)
		sprite.set_meta("support_surface_id", String(support.surface_id))
		sprite.set_meta("support_y_world", float(support.y))
		sprite.set_meta("support_x_world", target_position.x)
		sprite.set_meta("used_anchor_fallback", used_anchor_fallback)
		add_child(sprite)
		placement_count += 1
	# Surface IDs are retained for integration/QC; no route geometry is changed.
	var map_landmark_data: Variant = map_data.get("landmarks", {})
	if map_landmark_data is Dictionary:
		var surface_ids := {}
		for key in map_landmark_data:
			var landmark_data: Variant = map_landmark_data[key]
			if landmark_data is Dictionary:
				surface_ids[String(key)] = String(landmark_data.get("surface_id", ""))
		set_meta("map_landmark_keys", map_landmark_data.keys())
		set_meta("map_landmark_surfaces", surface_ids)
	parent.add_child(self)

## Finds the closest same-region repair surface at x by piecewise-linear
## interpolation, limited to points within max_vertical_distance of target_y.
static func sample_support_surface(map_data: Dictionary, region: String, world_x: float, target_y: float, max_vertical_distance := 250.0) -> Dictionary:
	var scale_factor := float(map_data.get("scale", 1.0))
	if scale_factor <= 0.0:
		return {}
	var best := {}
	var best_delta := max_vertical_distance + 0.001
	for solid_value in map_data.get("solids", []):
		if not solid_value is Dictionary:
			continue
		var solid: Dictionary = solid_value
		var solid_id := String(solid.get("id", ""))
		if not solid_id.begins_with("repair_") or String(solid.get("region", "")) != region:
			continue
		var points: Array = solid.get("surface", [])
		for index in range(points.size() - 1):
			var a: Variant = points[index]
			var b: Variant = points[index + 1]
			if not a is Array or not b is Array or a.size() < 2 or b.size() < 2:
				continue
			var ax := float(a[0]) * scale_factor
			var ay := float(a[1]) * scale_factor
			var bx := float(b[0]) * scale_factor
			var by := float(b[1]) * scale_factor
			if absf(bx - ax) < 0.0001 or world_x < minf(ax, bx) - 0.001 or world_x > maxf(ax, bx) + 0.001:
				continue
			var t := clampf((world_x - ax) / (bx - ax), 0.0, 1.0)
			var support_y := lerpf(ay, by, t)
			var delta := absf(support_y - target_y)
			if delta <= max_vertical_distance and delta < best_delta:
				best_delta = delta
				best = {"y": support_y, "surface_id": solid_id}
	return best

static func _landmark_region(map_data: Dictionary, landmark_data: Dictionary) -> String:
	var surface_id := String(landmark_data.get("surface_id", ""))
	for solid_value in map_data.get("solids", []):
		if solid_value is Dictionary and String(solid_value.get("id", "")) == surface_id:
			return String(solid_value.get("region", ""))
	return ""

func _skip_placement(placement: Dictionary, reason: String) -> void:
	var detail := "%s: %s" % [String(placement.get("id", "unknown")), reason]
	skipped_placements.append(detail)
	push_warning("PaintedSceneProps skipped placement: " + detail)

static func _as_vector2(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return Vector2.ZERO

func _fail(message: String) -> void:
	last_error = message
	push_error("PaintedSceneProps: " + message)
