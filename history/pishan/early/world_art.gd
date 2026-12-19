extends Node2D
## Original Maaot crops plus separately attributed AI biome and Huashan props.
## Source-pack crops and generated biome art are recorded separately in the manifest.

const ASSET_ROOT := "res://assets/map/mossy-cavern/"
const BIOME_ROOT := ASSET_ROOT + "variants/biomes/"
const TERRAIN_SHADER := preload("res://assets/map/mossy-cavern/terrain.gdshader")
var camera: Camera2D
var _columns: Array[Texture2D] = []
var _view_size := Vector2(1280, 720)
var _view_center := Vector2.ZERO
var _clock := 0.0

static func _load_texture(file_name: String) -> Texture2D:
	var path := ASSET_ROOT + file_name
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

static func _load_biome_texture(biome: String, file_name: String) -> Texture2D:
	var path := BIOME_ROOT + biome + "/" + file_name
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return _load_texture(file_name)

static func _biome_weights(world_y: float) -> Vector3:
	var summit := 1.0 - smoothstep(-1650.0, -1150.0, world_y)
	var underworld := smoothstep(750.0, 1150.0, world_y)
	return Vector3(maxf(0.0, 1.0 - summit - underworld), summit, underworld)

static func add_backdrop(parent: Node2D, active_camera: Camera2D = null) -> Node2D:
	var backdrop := load("res://world_art.gd").new() as Node2D
	backdrop.name = "PaintedParallaxWorld"
	backdrop.set("camera", active_camera)
	backdrop.z_index = -100
	parent.add_child(backdrop)
	return backdrop

static func terrain_texture() -> Texture2D:
	return _load_biome_texture("foothill", "stone-fill.png")

static func skin_terrain(polygon: Polygon2D, biome: String = "mountain") -> void:
	polygon.texture = terrain_texture()
	polygon.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var uv := PackedVector2Array()
	for vertex in polygon.polygon:
		uv.append(vertex * 0.9)
	polygon.uv = uv
	var skin := ShaderMaterial.new()
	skin.shader = TERRAIN_SHADER

	skin.set_shader_parameter("tint", Color("202e31"))
	skin.set_shader_parameter("rim_texture", _load_biome_texture("foothill", "rock-edge.png"))
	skin.set_shader_parameter("summit_rim_texture", _load_biome_texture("summit", "rock-edge.png"))
	skin.set_shader_parameter("underworld_rim_texture", _load_biome_texture("underworld", "rock-edge.png"))
	skin.set_shader_parameter("summit_texture", _load_biome_texture("summit", "stone-fill.png"))
	skin.set_shader_parameter("underworld_texture", _load_biome_texture("underworld", "stone-fill.png"))
	polygon.material = skin
	polygon.color = Color.WHITE
	polygon.ready.connect(func(): _dress_terrain.call_deferred(polygon, biome))

static func _dress_terrain(polygon: Polygon2D, _biome: String) -> void:
	var root := polygon.get_parent().get_parent()
	if root.has_meta("continuous_art_built"):
		return
	root.set_meta("continuous_art_built", true)
	var started := Time.get_ticks_usec()
	var terrain: Array = root.get("terrain_polygons")
	var distance_texture := _load_texture("huashan-oct02/solid-distance-data.png")
	var contract_path := ASSET_ROOT + "huashan-oct02/distance-contract.json"
	var contract = JSON.parse_string(FileAccess.get_file_as_string(contract_path)) if FileAccess.file_exists(contract_path) else null
	var coordinate_arrays: Array = []
	for solid in terrain:
		var coordinates: Array = []
		for point in solid.polygon:
			coordinates.append([point.x, point.y])
		coordinate_arrays.append(coordinates)
	var geometry_hash := JSON.stringify(coordinate_arrays).sha256_text()
	var use_distance: bool = distance_texture != null and contract is Dictionary and contract.get("geometry_sha256", "") == geometry_hash
	if not use_distance:
		push_warning("PISHAN_ART: missing or outdated global rock-distance data; using existing boundary shading. Regenerate with tools/art_oct02_export_geometry.gd and tools/art_oct02_distance.py.")
	root.set_meta("art_geometry_hash", geometry_hash)
	root.set_meta("art_global_distance_valid", use_distance)

	var solids: Array = []
	for solid in terrain:
		var bounds := Rect2(solid.polygon[0], Vector2.ZERO)
		for point in solid.polygon:
			bounds = bounds.expand(point)
		solids.append({"polygon": solid.polygon, "bounds": bounds.grow(0.1)})
	# Spatial buckets limit solid and edge checks to nearby geometry.
	var solid_index: Dictionary = {}
	for solid_id in solids.size():
		var bounds: Rect2 = solids[solid_id].bounds
		for cell_x in range(floori(bounds.position.x/256.0),floori(bounds.end.x/256.0)+1):
			for cell_y in range(floori(bounds.position.y/256.0),floori(bounds.end.y/256.0)+1):
				var bucket := Vector2i(cell_x,cell_y)
				if not solid_index.has(bucket):
					solid_index[bucket] = []
				solid_index[bucket].append(solid_id)
	var indexed_at := Time.get_ticks_usec()
	var exposed: Array = []
	for solid in terrain:
		var pts: PackedVector2Array = solid.polygon
		for index in pts.size():
			var a: Vector2 = pts[index]
			var b: Vector2 = pts[(index + 1) % pts.size()]
			var tangent := (b-a).normalized()
			if a.distance_to(b) < 3.0:
				continue
			var normal := Vector2(tangent.y,-tangent.x)
			if Geometry2D.is_point_in_polygon((a+b)*0.5+normal*4.0,pts):
				normal = -normal
			var midpoint := (a+b)*0.5
			var buried := false
			var outside := midpoint+normal*4.0
			for other_id in solid_index.get(Vector2i(floori(outside.x/256.0),floori(outside.y/256.0)),[]):
				var other: Dictionary = solids[other_id]
				if other.bounds.has_point(outside) and Geometry2D.is_point_in_polygon(outside,other.polygon):
					buried = true
					break
			if buried:
				continue
			exposed.append(Vector4(a.x,a.y,b.x,b.y))
	var exposed_at := Time.get_ticks_usec()
	# Rock rims are sampled inside each solid material, so open cavities stay clear.
	var boundary_index: Dictionary = {}
	for edge_id in exposed.size():
		var boundary: Vector4 = exposed[edge_id]
		for cell_x in range(floori(minf(boundary.x,boundary.z)/256.0),floori(maxf(boundary.x,boundary.z)/256.0)+1):
			for cell_y in range(floori(minf(boundary.y,boundary.w)/256.0),floori(maxf(boundary.y,boundary.w)/256.0)+1):
				var bucket := Vector2i(cell_x,cell_y)
				if not boundary_index.has(bucket):
					boundary_index[bucket] = []
				boundary_index[bucket].append(edge_id)
	var rims_at := Time.get_ticks_usec()
	# Every physical fragment receives nearest exposed boundaries for rock-depth fade.
	for body in root.get_children():
		if not body is StaticBody2D:
			continue
		for rock in body.get_children():
			if not rock is Polygon2D or not rock.material is ShaderMaterial:
				continue
			var center := Vector2.ZERO
			for point in rock.polygon:
				center += point
			center /= float(rock.polygon.size())
			var nearest: Array = []
			var candidate_ids: Dictionary = {}
			for cell_x in range(floori((center.x-600.0)/256.0),floori((center.x+600.0)/256.0)+1):
				for cell_y in range(floori((center.y-600.0)/256.0),floori((center.y+600.0)/256.0)+1):
					for edge_id in boundary_index.get(Vector2i(cell_x,cell_y),[]):
						candidate_ids[edge_id] = true
			var ordered_ids := candidate_ids.keys()
			ordered_ids.sort()
			for edge_id in ordered_ids:
				var boundary: Vector4 = exposed[edge_id]
				var distance := Geometry2D.get_closest_point_to_segment(center,Vector2(boundary.x,boundary.y),Vector2(boundary.z,boundary.w)).distance_squared_to(center)
				if distance >= 360000.0 or (nearest.size() == 8 and distance >= nearest[-1].distance):
					continue
				var slot := nearest.size()
				while slot > 0 and distance < nearest[slot-1].distance:
					slot -= 1
				nearest.insert(slot, {"edge":boundary,"distance":distance})
				if nearest.size() > 8:
					nearest.pop_back()
			var edges := PackedVector4Array()
			for index in mini(8,nearest.size()):
				edges.append(nearest[index].edge)
			while edges.size()<8:
				edges.append(Vector4(0,0,0,0))
			if use_distance:
				rock.material.set_shader_parameter("global_distance_texture", distance_texture)
			rock.material.set_shader_parameter("use_global_distance", use_distance)
			rock.material.set_shader_parameter("boundaries",edges)
			rock.material.set_shader_parameter("boundary_count",mini(8,nearest.size()))

	root.set_meta("art_build_usec", Time.get_ticks_usec()-started)
	if OS.get_environment("PISHAN_PROFILE_ART") == "1":
		print("ART_BUILD_MS=%s EXPOSED=%s HASH=%s PHASE_MS=%s" % [(Time.get_ticks_usec()-started)/1000.0,exposed.size(),exposed.hash(), Vector4(indexed_at-started,exposed_at-indexed_at,rims_at-exposed_at,Time.get_ticks_usec()-rims_at)/1000.0])

static func add_accent(parent: Node2D, kind: String, at: Vector2, scale_factor: float = 1.0) -> Node2D:
	var accent := Node2D.new()
	accent.name = "PaintedAccent_%s_%d" % [kind, parent.get_child_count()]
	var grounded := _grounded_position(parent, at)
	if grounded.x == INF:
		accent.queue_free()
		return null
	accent.position = grounded
	accent.z_index = -2
	var asset := "fern"
	var height := 48.0
	var underworld := _biome_weights(at.y).z > 0.5
	match kind:
		"forge", "bow":
			asset = "huashan-oct02/incense"
			height = 56.0
		"mother_foot", "mother_middle", "summit", "shrine", "soul":
			asset = "huashan-oct02/shrine"
			height = 64.0
		"lantern", "chamber", "tunnel", "secret":
			asset = "huashan-oct02/soul-lantern" if underworld else "huashan-oct02/incense"
			height = 48.0
		"portal_a", "portal_b", "underworld":
			asset = "huashan-oct02/soul-lantern" if underworld else "huashan-oct02/shrine"
			height = 62.0
		"crystals":
			asset = "huashan-oct02/soul-lantern"
			height = 44.0
		"stalk":
			asset = "stalk"
			height = 28.0
		"bamboo":
			asset = "huashan-oct02/bamboo"
			height = 38.0
	var texture := _load_texture(asset + ".png")
	if kind == "rock":
		texture = _load_texture("rock.png")
		height = 46.0
	if texture != null:
		var sprite := Sprite2D.new()
		sprite.texture = texture
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var factor := height * scale_factor / float(texture.get_height())
		sprite.scale = Vector2.ONE * factor
		sprite.position.y = -height * scale_factor * 0.5
		var weights := _biome_weights(at.y)
		var region_tint := Color("c7d4cd") * weights.x + Color("a5b4c9") * weights.y + Color("b8a5d3") * weights.z
		sprite.modulate = region_tint
		accent.add_child(sprite)
	parent.add_child(accent)
	return accent

static func _grounded_position(parent: Node2D, at: Vector2) -> Vector2:
	# Construction occurs before PhysicsServer sync. Query the authoritative solid
	# polygons directly, rather than snapping decoration to overlapping room hints.
	var terrain_data = parent.get("terrain_polygons")
	if not terrain_data is Array:
		return at
	var candidates: Array[float] = []
	for terrain in terrain_data:
		var points: PackedVector2Array = terrain.polygon
		for index in points.size():
			var a: Vector2 = points[index]
			var b: Vector2 = points[(index + 1) % points.size()]
			if absf(b.x - a.x) < 0.01 or at.x < minf(a.x, b.x) or at.x > maxf(a.x, b.x):
				continue
			var y := lerpf(a.y, b.y, (at.x - a.x) / (b.x - a.x))
			if y >= at.y - 22.0 and y <= at.y + 1000.0:
				candidates.append(y)
	candidates.sort()
	for y in candidates:
		var above := Vector2(at.x, y - 14.0)
		var below := Vector2(at.x, y + 9.0)
		var above_blocked := false
		var below_solid := false
		for terrain in terrain_data:
			above_blocked = above_blocked or Geometry2D.is_point_in_polygon(above, terrain.polygon)
			below_solid = below_solid or Geometry2D.is_point_in_polygon(below, terrain.polygon)
			if above_blocked and below_solid:
				break
		if not above_blocked and below_solid:
			return Vector2(at.x, y + 5.0)
	return Vector2(INF, INF)

static func add_room_decor(parent: Node2D, rooms: Array) -> void:
	# Main-route incense, branch-entry shrines, and underworld return lights have
	# distinct locations taken from authoritative room/corridor metadata.
	for room in rooms:
		var points: PackedVector2Array = room.get("floor_points", PackedVector2Array())
		if points.size() < 2:
			continue
		var region := String(room.get("region", "mountain"))
		var room_id := String(room.get("id", ""))
		var is_branch := room_id.begins_with("branch_")
		if room.has("decor_position") and not is_branch and room_id.hash() % 3 == 0:
			var kind := "lantern" if region == "underworld" else "forge"
			add_accent(parent, kind, room.decor_position, 0.76)
		for index in points.size() - 1:
			var a: Vector2 = points[index]
			var b: Vector2 = points[index + 1]
			if a.distance_to(b) < 180.0:
				continue
			var at := a.lerp(b, 0.42)
			if region == "underworld":
				continue # Underworld vegetation is replaced by authored route lights.
			var kind := "bamboo" if (index + room_id.hash()) % 3 == 0 else "fern"
			if at.y < -1450.0:
				kind = "rock"
			add_accent(parent, kind, at, 0.65)
		if region != "underworld" and room_id.hash() % 4 == 0:
			var natural_at := points[0].lerp(points[-1], 0.68)
			add_accent(parent, "rock" if natural_at.y < -1450.0 else "fern", natural_at, 0.65)
		# A small source-pack reed remains only in the mountain root niche.
		if room_id == "branch_foot_root_secret_00":
			add_accent(parent, "stalk", points[0].lerp(points[-1], 0.3), 0.8)
	var corridor_data = parent.get("corridors")
	if corridor_data is Array:
		for corridor in corridor_data:
			var id := String(corridor.get("id", ""))
			if not id.contains("loop") and not String(corridor.get("kind", "")).contains("secret"):
				continue
			var points: PackedVector2Array = corridor.get("floor_points", PackedVector2Array())
			if points.size() < 2:
				continue
			var kind := "crystals" if String(corridor.get("region", "")) == "underworld" else "shrine"
			add_accent(parent, kind, points[0].lerp(points[1], 0.22), 0.78)
			if id.contains("loop"):
				add_accent(parent, kind, points[-2].lerp(points[-1], 0.78), 0.78)
			if id == "reed_secret":
				add_accent(parent, "bamboo", points[-2].lerp(points[-1], 0.5), 0.9)
	# These gateway positions are the existing map-data contract, never new art geometry.
	var gates: Dictionary = load("res://map_data.gd").GATES
	for gate in gates.values():
		var at: Vector2 = gate.position
		add_accent(parent, "forge", at + Vector2(-115.0, 110.0), 0.8)

func _ready() -> void:
	_columns = [
		_load_biome_texture("foothill", "column.png"),
		_load_biome_texture("summit", "column.png"),
		_load_biome_texture("underworld", "column.png")
	]
	set_process(true)

func _process(delta: float) -> void:
	_clock += delta
	if not is_instance_valid(camera):
		camera = get_viewport().get_camera_2d()
	if is_instance_valid(camera):
		_view_center = camera.get_screen_center_position()
		_view_size = get_viewport_rect().size / camera.zoom
		global_position = _view_center
	queue_redraw()

func _draw() -> void:
	var bounds := Rect2(-_view_size, _view_size * 2.0)
	var weights := _biome_weights(_view_center.y)
	var backdrop_color := Color("102c33") * weights.x + Color("182739") * weights.y + Color("1d1c2e") * weights.z
	draw_rect(bounds, backdrop_color)
	# Overlapping authored columns create depth; there are no tiled plate seams.
	for layer in 3:
		var factor := 0.10 + float(layer) * 0.10
		var spacing := 890.0 - float(layer) * 100.0
		var x_offset := fposmod(_view_center.x * factor, spacing)
		var height := _view_size.y * (1.1 + float(layer) * 0.20)
		var width := height * float(_columns[0].get_width()) / float(_columns[0].get_height())
		var count := int(ceil(_view_size.x / spacing)) + 4
		for index in range(-count, count):
			var x := float(index) * spacing - x_offset + sin(float(index * 17 + layer * 37)) * spacing * 0.32
			var variation := 0.65 + 0.5 * (sin(float(index * 19 + layer * 7)) * 0.5 + 0.5)
			var y := -height * 0.32 + sin(float(index * 13 + layer)) * 160.0
			var column_rect := Rect2(Vector2(x, y), Vector2(width * variation, height * variation))
			var depth_alpha := 0.10 + float(layer) * 0.065
			var depth_tint := Color(0.40, 0.55, 0.59) * weights.x + Color(0.43, 0.54, 0.69) * weights.y + Color(0.50, 0.39, 0.65) * weights.z
			for biome_id in 3:
				if weights[biome_id] > 0.01:
					draw_texture_rect(_columns[biome_id], column_rect, false, Color(depth_tint.r, depth_tint.g, depth_tint.b, weights[biome_id] * depth_alpha))
	for index in 26:
		var base := Vector2(float((index * 313) % 1280) / 1280.0, float((index * 197) % 720) / 720.0)
		var drift := Vector2(sin(_clock * 0.2 + float(index)) * 14.0, sin(_clock * 0.31 + float(index * 2)) * 10.0)
		var at := (base - Vector2.ONE * 0.5) * _view_size + drift
		var mote_color := Color("64d6c5") * weights.x + Color("98baf4") * weights.y + Color("bd81eb") * weights.z
		mote_color.a = 0.2 + 0.09 * sin(_clock + float(index))
		draw_circle(at, 1.5, mote_color)


