extends RefCounted
## Natural mountain presentation. The tread is registered to the authored contact.
const GRANITE = preload("res://assets/map/terrain_v2/foothill-granite.png")
const TREAD = preload("res://maps/terrain_v2/green_tread.png")
const PLANTS = preload("res://assets/map/natural_surfaces/mountain-plants.png")
const SHAN_MATERIALS = preload("res://maps/terrain_v2/shan_materials.gd")
const EARTH_FACES := ["central_lower_main", "central_lower_west", "central_portal_court", "west_foot_platform", "east_foot_west", "east_bottom_court"]
# Atlas rectangles select the four existing plants; no raster processing is used.
const PLANT_REGIONS := [Rect2(82, 196, 610, 296), Rect2(824, 130, 650, 363), Rect2(107, 626, 600, 365), Rect2(830, 630, 595, 362)]
const PLANT_WIDTHS := [78.0, 82.0, 64.0, 60.0]
const TREAD_CONTACT_ROW := 46.0
const TREAD_PIXEL_SCALE := 0.309
const BANK_PIXEL_HEIGHT := 0.27
static var _leaf_atlas: Texture2D

static func uses_earth_road(surface: PackedVector2Array, region: String, id: String, map_scale: float) -> bool:
	if region != "mountain" or not id.begins_with("repair_") or surface.size() < 2:
		return false
	if id == SHAN_MATERIALS.EAST_FOOT_DECK or id == SHAN_MATERIALS.EAST_FOOT_STAIR:
		return false # Preserve the visible wood deck and its adjoining stone flight.
	var midpoint := surface[0].lerp(surface[-1], 0.5)
	# Leave the exposed upper ridges and all of the underworld rocky. Mid-height
	# paths retain occasional bare stone stretches rather than a uniform carpet.
	return midpoint.y >= 310.0 * map_scale or (midpoint.y >= 240.0 * map_scale and id.hash() % 3 != 0)

static func apply_earth(rock: Polygon2D, region: String, id: String, surface: PackedVector2Array, map_scale: float) -> void:
	var source_id := id.trim_prefix("split_")
	if region != "mountain" or not (source_id in EARTH_FACES or uses_earth_road(surface, region, source_id, map_scale)):
		return
	rock.texture = GRANITE
	rock.modulate = Color.WHITE
	var uv := PackedVector2Array()
	for point in rock.polygon:
		uv.append(point * Vector2(0.88, 0.79))
	rock.uv = uv
	rock.set_meta("natural_earth", true)

static func add_road(host: Node2D, surface: PackedVector2Array, id: String, map_scale: float, landmarks: Dictionary, cut: PackedVector2Array = PackedVector2Array()) -> void:
	var points := surface.duplicate()
	if points[0].x > points[-1].x:
		points.reverse()
	var distances: Array[float] = [points[0].x]
	for i in range(1, points.size()):
		distances.append(distances[-1] + points[i - 1].distance_to(points[i]))
	var layer := Node2D.new()
	layer.name = "NaturalRoad_" + id
	# Parent is the returned TerrainSkin: the existing split owns visibility.
	layer.z_index = 1
	layer.set_meta("contact_surface", surface)
	layer.set_meta("split_cut", cut)
	host.add_child(layer)
	var polygon := PackedVector2Array()
	for i in points.size():
		polygon.append(points[i] - Vector2(0, TREAD_CONTACT_ROW * BANK_PIXEL_HEIGHT))
	for i in range(points.size() - 1, -1, -1):
		polygon.append(points[i] + Vector2(0, (TREAD.get_height() - TREAD_CONTACT_ROW) * BANK_PIXEL_HEIGHT))
	var pieces: Array[PackedVector2Array] = [polygon]
	if not cut.is_empty():
		pieces = Geometry2D.clip_polygons(polygon, cut)
	for piece in pieces:
		var band := Polygon2D.new()
		band.name = "MossRockTread"
		band.polygon = piece
		var piece_uv := PackedVector2Array()
		for point in piece:
			piece_uv.append(_road_uv(point, points, distances))
		band.uv = piece_uv
		band.texture = TREAD
		band.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR
		band.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		band.modulate = Color("e2e9ec")
		if id == "repair_landing_000":
			# The two adjoining ramps overlap this short, level spawn contact.
			band.z_index = 1
		layer.add_child(band)
	# Flower and fern silhouettes stay behind the player (player z=5). Short
	# landing pads, steep slopes and landmark interaction spaces remain clear.
	if id == "repair_flight_028" or id.begins_with("repair_landing") or distances[-1] - distances[0] < 420.0:
		return
	var plant_count := 3 if distances[-1] - distances[0] > 850.0 else 2
	for slot in plant_count:
		var distance := lerpf(distances[0], distances[-1], (float(slot) + 0.65) / float(plant_count))
		for i in range(1, points.size()):
			if distance > distances[i]:
				continue
			var segment := points[i] - points[i - 1]
			var point := points[i - 1].lerp(points[i], (distance - distances[i - 1]) / maxf(0.001, distances[i] - distances[i - 1]))
			if absf(segment.y) > absf(segment.x) * 0.65 or _near_landmark(point, landmarks, map_scale) or _near_cut(point, cut):
				break
			_add_plant(layer, point, id, slot, segment)
			break

static func refresh_split(host: Node2D, opened: bool, cut: PackedVector2Array) -> void:
	# The apron extends beyond the one-way contact plane. Clip its visual
	# overhangs through the map's existing split refresh hook.
	for layer in host.find_children("NaturalRoad_*", "Node2D", true, false):
		if not layer.has_meta("split_band_count"):
			var points: PackedVector2Array = layer.get_meta("contact_surface").duplicate()
			if points[0].x > points[-1].x:
				points.reverse()
			var distances: Array[float] = [points[0].x]
			for i in range(1, points.size()):
				distances.append(distances[-1] + points[i - 1].distance_to(points[i]))
			var count := 0
			for child in layer.get_children():
				if not child is Polygon2D or Geometry2D.intersect_polygons(child.polygon, cut).is_empty():
					continue
				child.set_meta("closed_tread_band", true)
				for piece in Geometry2D.clip_polygons(child.polygon, cut):
					var band := child.duplicate() as Polygon2D
					band.name = "OpenMossRockTread"
					band.remove_meta("closed_tread_band")
					band.set_meta("open_tread_band", true)
					band.polygon = piece
					var uv := PackedVector2Array()
					for point in piece:
						uv.append(_road_uv(point, points, distances))
					band.uv = uv
					layer.add_child(band)
					count += 1
			layer.set_meta("split_band_count", count)
		layer.set_meta("render_split_open", opened)
		for child in layer.get_children():
			if child.has_meta("closed_tread_band"):
				child.visible = not opened
			elif child.has_meta("open_tread_band"):
				child.visible = opened
			elif child is Sprite2D:
				child.visible = not child.has_meta("bank_below_sign") and (not opened or not _near_cut(child.get_meta("surface_point"), cut))
static func _road_uv(point: Vector2, surface: PackedVector2Array, distances: Array[float]) -> Vector2:
	for i in range(1, surface.size()):
		if point.x > surface[i].x and i < surface.size() - 1:
			continue
		var weight := (point.x - surface[i - 1].x) / maxf(0.001, surface[i].x - surface[i - 1].x)
		var contact_y := lerpf(surface[i - 1].y, surface[i].y, weight)
		return Vector2(lerpf(distances[i - 1], distances[i], weight) / TREAD_PIXEL_SCALE, TREAD_CONTACT_ROW + (point.y - contact_y) / BANK_PIXEL_HEIGHT)
	return Vector2.ZERO

static func _near_cut(point: Vector2, cut: PackedVector2Array) -> bool:
	if cut.is_empty():
		return false
	if Geometry2D.is_point_in_polygon(point, cut):
		return true
	for i in cut.size():
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, cut[i], cut[(i + 1) % cut.size()])) < 48.0:
			return true
	return false

static func _near_landmark(point: Vector2, landmarks: Dictionary, map_scale: float) -> bool:
	for landmark in landmarks.values():
		var pos: Array = landmark.pos
		var location := Vector2(float(pos[0]), float(pos[1])) * map_scale
		if absf(point.x - location.x) < 140.0 and absf(point.y - location.y) < 105.0:
			return true
	return false

# Cache the grass and fern row once. The source atlas has no mipmaps.
static func _leaf_texture() -> Texture2D:
	if _leaf_atlas == null:
		_leaf_atlas = PLANTS
		var row := PLANTS.get_image()
		if row and not row.is_empty() and not row.is_compressed():
			row.crop(row.get_width(), row.get_height() >> 1)
			if row.generate_mipmaps() == OK:
				_leaf_atlas = ImageTexture.create_from_image(row)
	return _leaf_atlas

static func _add_plant(host: Node2D, point: Vector2, id: String, slot: int, segment: Vector2) -> void:
	var kind := posmod(id.hash() + slot, PLANT_REGIONS.size())
	var foliage := kind < 2
	var atlas := AtlasTexture.new()
	atlas.atlas = _leaf_texture() if foliage else PLANTS
	atlas.region = PLANT_REGIONS[kind]
	atlas.filter_clip = true
	var sprite := Sprite2D.new()
	sprite.name = "NaturalPlant_%s_%d" % [id, slot]
	sprite.texture = atlas
	sprite.centered = false
	var pixel_scale: float = PLANT_WIDTHS[kind] / atlas.region.size.x
	sprite.scale = Vector2.ONE * pixel_scale
	# Let the lower edge follow the path without leaning the tall fronds.
	var inset := 9.0 if foliage else 6.0
	sprite.position = point
	sprite.offset = Vector2(-atlas.region.size.x * 0.5, -atlas.region.size.y + inset / pixel_scale)
	sprite.rotation = segment.angle()
	if foliage:
		sprite.skew = -sprite.rotation
		sprite.modulate = Color("b6c2ad")
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		sprite.modulate = Color("a4b2a1")
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.z_index = 2
	sprite.set_meta("natural_plant_kind", kind)
	sprite.set_meta("surface_point", point)
	host.add_child(sprite)
