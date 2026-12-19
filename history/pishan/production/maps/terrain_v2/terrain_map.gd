extends "res://maps/painted_map.gd"
## Opt-in replacement through the scene's Script resource; base gameplay stays owned
## by painted_map.gd. No player, scenery manager, combat or campaign overrides.
const TERRAIN_PROFILE = preload("res://assets/map/terrain_v2/terrain_profile.tres")
const NATURAL_SURFACE = preload("res://maps/terrain_v2/natural_surface.gd")
const MOON_LEDGE := preload("res://maps/terrain_v2/moon_ledge.gd")
var natural_source_surfaces: Dictionary = {}
var natural_road_skins: Dictionary = {}
var terrain_v2_active := false
var terrain_v2_build_usec := 0
var terrain_v2_collision_count := 0

func _build_world() -> void:
	var started := Time.get_ticks_usec()
	for solid in map_data.solids:
		var surface := PackedVector2Array()
		for point in solid.get("surface", []):
			surface.append(pixel_to_world(point))
		natural_source_surfaces[String(solid.id)] = surface
	super._build_world()
	if collision_source_sha256 != TERRAIN_PROFILE.source_sha256:
		push_warning("Terrain v2 profile is stale; using the original terrain safely. Re-run bake_terrain.gd.")
		return
	for solid in map_data.solids:
		var id := String(solid.id)
		var body: StaticBody2D = bodies[id]
		if id.begins_with("repair_"):
			# These are deliberately one-way platforms, not climbable solid
			# walls. Their contact plane and drop-through behavior must stay thin;
			# a thick one-way polygon incorrectly catches the player's sides.
			var visual_index := 0
			for shelf in TERRAIN_PROFILE.solids.get(id, []):
				var skin := _make_rock(shelf, String(solid.region), id, visual_index)
				if String(solid.region) == "mountain" and id == SHAN_MATERIALS.EAST_FOOT_DECK:
					# The wood strip is the deck. Its one-way contact has no solid apron.
					skin.hide()
				visual_index += 1
			terrain_v2_collision_count += body.get_child_count()
			body.set_meta("terrain_v2", true)
			continue
		for child in body.get_children():
			if child is CollisionPolygon2D:
				body.remove_child(child)
				child.free()
		var index := 0
		for points in TERRAIN_PROFILE.solids.get(id, []):
			var polygon: PackedVector2Array = points
			var collision := CollisionPolygon2D.new()
			collision.name = "TracedSolidCollision_%02d" % index
			collision.polygon = polygon
			collision.one_way_collision = bool(solid.get("one_way", false))
			body.add_child(collision)
			_make_rock(polygon, String(solid.region), id, index)
			index += 1
			terrain_v2_collision_count += 1
		body.set_meta("terrain_v2", true)
	terrain_v2_active = true
	terrain_v2_build_usec = Time.get_ticks_usec() - started

func _add_terrain_skin(points: PackedVector2Array, region: String, solid_id: String, index: int) -> Polygon2D:
	# The fallback is complete when the source changes, rather than showing stale
	# pre-baked geometry over a newer map from another integration task.
	if collision_source_sha256 != TERRAIN_PROFILE.source_sha256:
		return super._add_terrain_skin(points, region, solid_id, index)
	if terrain_v2_active:
		return _make_rock(points, region, solid_id, index)
	return null

func _add_road_skin(surface: PackedVector2Array, region: String, solid_id: String) -> void:
	# Keep the authored upper texture band and its public UV/contact contract.
	# Its dangling edge now sits inside the larger weathered shelf below.
	super._add_road_skin(surface, region, solid_id)
	if collision_source_sha256 != TERRAIN_PROFILE.source_sha256:
		return
	# Top contact remains exactly at the authored, gently rolling surface. A
	# narrow moss rim communicates it without the old oversized dangling fringe.
	var lip := Line2D.new()
	lip.name = "RoadRim_" + solid_id
	lip.points = surface
	lip.width = 7.0
	lip.default_color = Color("899478") if region == "mountain" else Color("9b8ba9")
	if region == "mountain" and solid_id == SHAN_MATERIALS.EAST_FOOT_DECK:
		lip.width = 3.0
		lip.default_color = Color("8b6f54")
	elif region == "mountain" and solid_id == SHAN_MATERIALS.EAST_FOOT_STAIR:
		lip.width = 3.0
		lip.default_color = Color("89929b")
	lip.joint_mode = Line2D.LINE_JOINT_ROUND
	lip.begin_cap_mode = Line2D.LINE_CAP_ROUND
	lip.end_cap_mode = Line2D.LINE_CAP_ROUND
	lip.antialiased = true
	lip.z_index = 1
	add_child(lip)
	if NATURAL_SURFACE.uses_earth_road(surface, region, solid_id, map_scale):
		# Preserve the authored StoneSkin mesh and UV contract for diagnostics.
		get_node("StoneSkin_" + solid_id).hide()
		lip.hide() # The rock tread communicates contact without a line over the split.
	elif solid_id != SHAN_MATERIALS.EAST_FOOT_DECK:
		if not solid_id.begins_with("repair_ridge_step_"):
			var stone:=get_node("StoneSkin_"+solid_id) as Polygon2D
			stone.hide()
			lip.hide()
			var cold:=region=="underworld"
			var small:=solid_id.begins_with("repair_landing")
			var high:=surface[0].y<map_scale*147.0
			var style:int=MOON_LEDGE.JADE if cold else (MOON_LEDGE.SLATE if high else MOON_LEDGE.GREEN)
			var tint:=Color("d1bff4") if cold else Color("f4f0e6")
			MOON_LEDGE.trail(self,surface,solid_id,style,42.0 if small else 56.0,tint)

func _refresh_split_geometry() -> void:
	super._refresh_split_geometry()
	if is_instance_valid(central_split):
		NATURAL_SURFACE.refresh_split(self, central_split.opened, central_split.cut)
		if is_instance_valid(trail_path):trail_path.update_split(central_split.opened)
func _make_rock(points: PackedVector2Array, region: String, id: String, index: int) -> Polygon2D:
	var rock := Polygon2D.new()
	rock.name = "TerrainSkin_%s_%d" % [id, index]
	rock.polygon = points
	rock.texture = STONE_TEXTURES[region]
	rock.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	rock.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var uv := PackedVector2Array()
	for p in points:
		uv.append(p * 1.10)
	rock.uv = uv
	rock.modulate = Color("9dabb9") if region == "mountain" else Color("afa0ca")
	NATURAL_SURFACE.apply_earth(rock, region, id, natural_source_surfaces.get(id.trim_prefix("split_"), PackedVector2Array()), map_scale)
	if region == "mountain" and id.trim_prefix("split_") in SHAN_MATERIALS.COURTYARD_FACES:
		_shan_materials.paint_courtyard_face(rock)
	elif not rock.has_meta("natural_earth"):
		_paint_mountain_face(rock, region, id)
	rock.z_index = -1 if id.begins_with("repair_") else -2
	add_child(rock)
	var source_id := id.trim_prefix("split_")
	var surface: PackedVector2Array = natural_source_surfaces.get(source_id, PackedVector2Array())
	if NATURAL_SURFACE.uses_earth_road(surface, region, source_id, map_scale):
		var is_open_skin := id.begins_with("split_")
		var ownership_key := ("open_" if is_open_skin else "closed_") + source_id
		if not natural_road_skins.has(ownership_key):
			var cut := PackedVector2Array()
			if is_open_skin and is_instance_valid(central_split):
				cut = central_split.cut
			NATURAL_SURFACE.add_road(rock, surface, source_id, map_scale, map_data.landmarks, cut)
			natural_road_skins[ownership_key] = true
	return rock

# Local stage preview only. Keep the original terrain source and camera.
@onready var trail_marks:=preload("res://maps/trail_sample/p05.gd").new()
@onready var trail_path := preload("res://maps/trail_sample/p04.gd").new()
@onready var trail_sky := preload("res://maps/trail_sample/p09.gd").new()
func _ready() -> void:
	super._ready()
	if terrain_v2_active:
		trail_path.configure(self)
		trail_sky.configure(self)
		trail_marks.configure(self,trail_path)

func _sync_backdrop() -> void:
	super._sync_backdrop()
	if terrain_v2_active and is_instance_valid(trail_sky) and trail_sky.is_inside_tree() and not trial_active and camera.is_current():
		var rect:=get_viewport_rect()
		var xf:=get_viewport().get_canvas_transform().affine_inverse()
		trail_sky.frame(xf*rect.get_center(),xf.basis_xform(rect.size))
