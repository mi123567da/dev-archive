extends Node2D
class_name PaintedSceneProps
## Small static decor layer. Collision is built separately by the map.

const DATA_PATH := "res://data/painted_scene_props.json"
const EAST_RIDGE_LANDMARKS := preload("res://maps/trail_design/east_ridge_landmarks.gd")
const EAST_LANTERN := preload("res://maps/east_lantern/east_lantern.gd")
const RIDGE_ART := preload("res://maps/terrain_v2/ridge_prop.gd")
const COURTYARD_MIST := preload("res://assets/map/foothill-courtyard/silver-mist.png")

var last_error := ""
var placement_count := 0
var skipped_placements: Array[String] = []
var _sword_marker: Line2D
var _sword_label: Label
var _shrine_foot:=Rect2()

func _draw() -> void:
	# Part of the scenery layer itself. Keep each registered prop a single
	# independently inspectable sprite and never add a second collision.
	if _shrine_foot.has_area():
		draw_texture_rect(RIDGE_ART.PLINTH,_shrine_foot,false)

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
		var minimum_height := 32.0 if asset_key.begins_with("foothill_") else 96.0
		if height < minimum_height or height > 240.0:
			_fail("placement '%s' height must be %.0f..240 world units" % [String(placement.get("id", "")), minimum_height])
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
		sprite.z_index = int(placement.get("z", 0))
		sprite.centered = true
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var scale_factor := height / float(texture.get_height())
		sprite.scale = Vector2.ONE * scale_factor
		# A shallow embed lets broad stone bases meet the downhill side of a slope.
		var embed := float(placement.get("base_embed_world", 0.0))
		sprite.position = Vector2(target_position.x, float(support.y) - height * 0.5 + embed)
		sprite.set_meta("base_embed_world", embed)
		sprite.set_meta("support_surface_id", String(support.surface_id))
		sprite.set_meta("support_y_world", float(support.y))
		sprite.set_meta("support_x_world", target_position.x)
		sprite.set_meta("used_anchor_fallback", used_anchor_fallback)
		if sprite.name == &"summit_shrine":
			# Seat each end of the shrine on a projecting foundation. Its
			# contact still uses the landmark even if the slope is very steep.
			var width:=float(texture.get_width())*scale_factor+14.0
			var factor:=Vector2(width/611.0,40.0/223.0)
			var anchor:=Vector2(target_position.x,float(support.y)-3.5)
			_shrine_foot=Rect2(anchor-Vector2(314,260)*factor,RIDGE_ART.PLINTH.get_size()*factor)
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
	set_process(false)
	if parent.has_signal("campaign_changed"):
		_prepare_sword_marker.call_deferred(parent)
	if landmarks.has("spawn"):
		var mist := Sprite2D.new()
		mist.name = "FoothillSilverMist"
		mist.texture = COURTYARD_MIST
		mist.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		mist.position = _as_vector2(landmarks.spawn) + Vector2(28, -179)
		mist.scale = Vector2(1.55, 0.91)
		mist.z_index = -1
		add_child(mist)
		var plants := preload("res://assets/map/foothill-courtyard/botanical/courtyard_plants.gd").new()
		plants.name = "CourtyardPlants"
		plants.position = _as_vector2(landmarks.spawn)
		parent.add_child(plants)
	if map_data.has("east_ridge_markers"):
		var ridge_landmarks := EAST_RIDGE_LANDMARKS.new()
		parent.add_child(ridge_landmarks)
		ridge_landmarks.configure(map_data)
		if landmarks.has("bow") and parent.has_signal("campaign_changed"):
			EAST_LANTERN.new().configure(parent, _as_vector2(landmarks.bow))

func _prepare_sword_marker(world: Node2D) -> void:
	_sword_marker = world.get_node_or_null("SwordEncounterMarker") as Line2D
	if not is_instance_valid(_sword_marker):
		return
	_sword_marker.scale = Vector2.ONE * 0.58
	_sword_marker.default_color = Color("c0d8d6")
	for child in world.get_children():
		if child is Label and child.text.begins_with("剑术切磋"):
			_sword_label = child
			break
	if not is_instance_valid(_sword_label):
		return
	_sword_label.text = "切磋 · 可选"
	_sword_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sword_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sword_label.add_theme_font_size_override("font_size", 14)
	_sword_label.add_theme_color_override("font_outline_color", Color("122831"))
	_sword_label.add_theme_constant_override("outline_size", 4)
	_sword_label.size = Vector2(120, 0)
	_sword_label.position = _sword_marker.position - Vector2(60, 116)
	_sword_label.hide()
	_sword_marker.modulate.a = 0.0
	set_process(true)

func _process(_delta: float) -> void:
	var world := get_parent()
	var exploring: bool = not world.session_paused and not world.trial_active and not world.map_open and not world.controls.settings_open
	var distance: float = world.player.global_position.distance_to(_sword_marker.global_position) if exploring else 240.0
	_sword_label.visible = distance < 92.0
	_sword_label.modulate.a = 1.0 - smoothstep(72.0, 92.0, distance)
	_sword_marker.modulate.a = 0.9 * (1.0 - smoothstep(68.0, 210.0, distance))

## Finds the closest same-region repair surface at x by piecewise-linear
## interpolation, limited to points within max_vertical_distance of target_y.
static func sample_support_surface(map_data: Dictionary, region: String, world_x: float, target_y: float, max_vertical_distance := 250.0, minimum_y: float = -INF) -> Dictionary:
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
			if support_y < minimum_y:
				continue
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
