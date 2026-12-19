extends Node2D

const CHUNK_SIZE: float = 704.0
const COLUMN: float = 16.0
const FACE_CELL: float = 192.0
const WALK_SLOPE: float = 1.3
const INK: Color = Color("101e30")
const JADE_INK: Color = Color("132c3b")
const MOON: Color = Color("c7dcd6")
const GOLD: Color = Color("dcb679")
const JADE: Color = Color("87ceca")


class Brush:
	var origin: Vector2
	var vertices: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()

	func _init(anchor: Vector2) -> void:
		origin = anchor

	func triangle(first: Vector2, second: Vector2, third: Vector2, tint: Color, tip: Color) -> void:
		vertices.append(first - origin)
		vertices.append(second - origin)
		vertices.append(third - origin)
		colors.append(tint)
		colors.append(tint)
		colors.append(tip)

	func wash(first: Vector2, second: Vector2, third: Vector2, fourth: Vector2, light: Color, dark: Color) -> void:
		triangle(first, second, third, light, dark)
		triangle(third, fourth, first, dark, light)

	func mark(root: Vector2, tip: Vector2, width: float, tint: Color) -> void:
		var across: Vector2 = (tip - root).orthogonal().normalized() * (width * 0.5)
		triangle(root - across, root + across, tip, tint, Color(tint, tint.a * 0.55))

	func bake(key: Vector3i, granite: Texture2D) -> MeshInstance2D:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		var chunk: MeshInstance2D = MeshInstance2D.new()
		if key.z < 0 and granite != null:
			var uv: PackedVector2Array = PackedVector2Array()
			var uv_scale: Vector2 = Vector2(0.88, 0.79) / granite.get_size()
			for vertex: Vector2 in vertices:
				uv.append((vertex + origin) * uv_scale)
			arrays[Mesh.ARRAY_TEX_UV] = uv
			chunk.texture = granite
			chunk.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			chunk.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var surface: ArrayMesh = ArrayMesh.new()
		surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		chunk.name = "Cliff_%d_%d_%d" % [key.x, key.y, key.z]
		chunk.position = origin
		chunk.z_index = key.z
		chunk.mesh = surface
		return chunk


var _brushes: Dictionary[Vector3i, Brush] = {}
var _clearance: Dictionary[int, Array] = {}
var _faces: Dictionary[Vector2i, Array] = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _granite: Texture2D
var _summit_y: float = 0.0
var _foot_y: float = 1.0


func build(map: Node2D) -> void:
	z_index = -1
	if map.is_inside_tree() and not map.has_node(^"ForgeAxePath"):
		_bake.call_deferred(map)
	else:
		_bake(map)


func _bake(map: Node2D) -> void:
	if not is_instance_valid(map) or get_child_count() > 0:
		return
	var data: Dictionary = map.get("map_data")
	var unit: float = float(data.get("scale", 7.5))
	var bodies: Dictionary = map.get("bodies")
	_reserve_features(map, data, bodies, unit)
	_fade_overhang(map, data.get("central_split", {}), unit)
	var regions: Dictionary[String, bool] = {}
	var roads: Dictionary[String, PackedVector2Array] = {}
	for solid: Dictionary in data.get("solids", []):
		var id: String = String(solid.id)
		var body: StaticBody2D = bodies.get(id) as StaticBody2D
		if body == null or body is AnimatableBody2D:
			continue
		var kind: String = String(solid.kind)
		if map.get("terrain_v2_active") and (id in preload("res://maps/trail_sample/p04.gd").UPPER or id in preload("res://maps/trail_sample/p04.gd").LOWER):
			continue
		if id.begins_with("repair_"):
			var contact: PackedVector2Array = body.get_meta(&"platform_points")
			for index in range(1, contact.size()):
				_protect_trace(contact[index - 1], contact[index])
			if kind not in ["repair_flight", "repair_landing"] or id in ["repair_flight_017", "repair_flight_018"]:
				continue
			roads[id] = contact
		elif kind != "rock":
			continue
		regions[id] = String(solid.region) == "underworld"

	var edges: Dictionary[Vector4, String] = {}
	var active: Dictionary[String, bool] = {}
	var shelves: Array[Polygon2D] = []
	for child: Node in map.get_children():
		var skin: Polygon2D = child as Polygon2D
		if skin == null or not skin.visible or not String(skin.name).begins_with("TerrainSkin_"):
			continue
		var id: String = String(skin.name).trim_prefix("TerrainSkin_").rsplit("_", true, 1)[0]
		if id.begins_with("split_"):
			continue
		var outline: PackedVector2Array = skin.transform * skin.polygon
		if outline.size() < 3:
			continue
		if skin.has_meta(&"natural_earth"):
			if _granite == null:
				_granite = skin.texture
			if roads.has(id):
				shelves.append(skin)
		_index_face(outline)
		if Geometry2D.is_polygon_clockwise(outline):
			outline.reverse()
		active[id] = true
		for index in outline.size():
			var start: Vector2 = outline[index - 1]
			var finish: Vector2 = outline[index]
			if not edges.erase(Vector4(finish.x, finish.y, start.x, start.y)):
				edges[Vector4(start.x, start.y, finish.x, finish.y)] = id

	for edge: Vector4 in edges:
		if edge.z > edge.x and not roads.has(edges[edge]) and absf(edge.w - edge.y) < WALK_SLOPE * (edge.z - edge.x):
			_protect_trace(Vector2(edge.x, edge.y), Vector2(edge.z, edge.w))
	var painted: Dictionary = {}
	if map.get("terrain_v2_active"):
		painted = preload("res://maps/terrain_v2/crag_banks.gd").setup(map,self,edges)
	var sheltered: Dictionary[Vector2, Color] = {}
	# Share the outside normal of adjacent rock segments. Independent normals
	# left radial, sky-coloured slits around each rounded overhang.
	var rims: Dictionary[Vector2, Vector2] = {}
	for edge: Vector4 in edges:
		if painted.has(edges[edge]) or not regions.has(edges[edge]):
			continue
		var a := Vector2(edge.x, edge.y)
		var b := Vector2(edge.z, edge.w)
		var step := b - a
		if step.length_squared() < 0.0001 or (step.x >= 0.0 and absf(step.y) < WALK_SLOPE * step.x):
			continue
		var normal := step.orthogonal().normalized()
		rims[a] = rims.get(a, Vector2.ZERO) + normal
		rims[b] = rims.get(b, Vector2.ZERO) + normal
	for edge: Vector4 in edges:
		var id: String = edges[edge]
		if painted.has(id):
			continue
		if regions.has(id):
			var start: Vector2 = Vector2(edge.x, edge.y)
			var finish: Vector2 = Vector2(edge.z, edge.w)
			_weather_edge(start, finish, regions[id], rims)
			if roads.has(id) and edge.x > edge.z and absf(edge.w - edge.y) < WALK_SLOPE * (edge.x - edge.z):
				for point: Vector2 in [start, finish]:
					if _clear(Rect2(point, Vector2.ZERO).grow(4.0)):
						continue
					if _inside_rock(point + Vector2.DOWN * 4.0) and _inside_rock(point + Vector2(5, -10)) and _inside_rock(point + Vector2(-5, -10)):
						continue
					if _inside_rock(point + Vector2.UP * 48.0):
						var alpha: float = 0.24 + 0.30 * smoothstep(4.0, 16.0, _rim_depth(point))
						sheltered[point] = Color(0.68, 0.81, 0.96, alpha)
	for skin: Polygon2D in shelves:
		if not skin.vertex_colors.is_empty():
			continue
		var colors: PackedColorArray = PackedColorArray()
		var shaded: bool = false
		for point: Vector2 in skin.transform * skin.polygon:
			colors.append(sheltered[point] if sheltered.has(point) else Color.WHITE)
			shaded = shaded or sheltered.has(point)
		if shaded:
			skin.vertex_colors = colors
	var joints: Dictionary[Vector2, int] = {}
	for id: String in roads:
		if active.has(id) and not painted.has(id):
			_rng.seed = id.hash() ^ 0x4D6F7373
			_bank(roads[id], regions[id])
			var trace: PackedVector2Array = roads[id]
			if trace.size() < 2:
				continue
			for endpoint: Vector2 in [trace[0], trace[-1]]:
				var owners: int = joints.get(endpoint, 0)
				if owners == 1:
					_joint(endpoint, regions[id])
				joints[endpoint] = owners + 1
	for key: Vector3i in _brushes:
		var brush: Brush = _brushes[key]
		if not brush.vertices.is_empty():
			add_child(brush.bake(key, _granite))
	_granite = null
	_brushes.clear()
	_clearance.clear()
	_faces.clear()


func _brush(point: Vector2, behind: bool = false) -> Brush:
	var key: Vector3i = Vector3i(floori(point.x / CHUNK_SIZE), floori(point.y / CHUNK_SIZE), -3 if behind else 0)
	if not _brushes.has(key):
		_brushes[key] = Brush.new(Vector2(key.x, key.y) * CHUNK_SIZE)
	return _brushes[key]


func _fade_overhang(map: Node2D, split: Dictionary, unit: float) -> void:
	var seal: Node = map.get_node_or_null(^"CentralSplit")
	if seal == null or not split.has("core") or not split.has("channel"):
		return
	var heel: float = 0.0
	for pair: Array in split.core:
		heel = maxf(heel, float(pair[1]) * unit)
	var channel: PackedVector2Array = PackedVector2Array()
	for pair: Array in split.channel:
		channel.append(Vector2(float(pair[0]), float(pair[1])) * unit)
	if channel.is_empty():
		return
	var gap: Rect2 = _bounds(channel).grow(16.0)
	var surfaces: Array[Node] = seal.get_children()
	for child: Node in map.get_children():
		if String(child.name).begins_with("CentralFlanks"):
			surfaces.append(child)
	for child: Node in surfaces:
		var face: Polygon2D = child as Polygon2D
		if face == null or not face.vertex_colors.is_empty():
			continue
		var colors: PackedColorArray = PackedColorArray()
		var shaded: bool = false
		for point: Vector2 in face.polygon:
			var tint: Color = Color.WHITE
			if not gap.has_point(point) and point.y > heel - 82.0 * unit:
				var drift: float = sin(point.y * 0.043 + point.x * 0.087)
				var mist: float = smoothstep(heel - 82.0 * unit, heel, point.y + drift * 25.0)
				tint = Color.WHITE.lerp(Color(0.76, 0.87, 1.0, 1.0), mist)
				shaded = true
			colors.append(tint)
		if shaded:
			face.vertex_colors = colors


func _reserve_features(map: Node2D, data: Dictionary, bodies: Dictionary, unit: float) -> void:
	var split: Dictionary = data.get("central_split", {})
	for part: String in ["channel", "core", "approach"]:
		var points: PackedVector2Array = PackedVector2Array()
		for pair: Array in split.get(part, []):
			points.append(Vector2(float(pair[0]), float(pair[1])) * unit)
		if not points.is_empty():
			_reserve(_bounds(points).grow(16.0))
	var landmarks: Dictionary = data.get("landmarks", {})
	if landmarks.has("spawn") and landmarks.has("summit"):
		_summit_y = float(landmarks.summit.pos[1]) * unit
		_foot_y = float(landmarks.spawn.pos[1]) * unit
	var markers: Array = landmarks.values()
	markers.append_array(data.get("east_ridge_markers", []))
	for marker: Dictionary in markers:
		var pair: Array = marker.pos
		var center: Vector2 = Vector2(float(pair[0]), float(pair[1])) * unit
		_reserve(Rect2(center - Vector2(180, 170), Vector2(360, 222)))
	if not map.is_inside_tree():
		return
	var local: Transform2D = map.global_transform.affine_inverse()
	for platform: Node in map.get_tree().get_nodes_in_group(&"walkable_platforms"):
		if not map.is_ancestor_of(platform):
			continue
		if not platform is AnimatableBody2D and bodies.get(String(platform.name)) == platform:
			continue
		for shape: Node in platform.get_children():
			if shape is CollisionPolygon2D and not shape.polygon.is_empty():
				_reserve(_bounds(local * shape.global_transform * shape.polygon).grow_individual(20, 100, 20, 32))
			elif shape is CollisionShape2D and shape.shape != null:
				var box: Rect2 = local * shape.global_transform * shape.shape.get_rect()
				_reserve(box.grow_individual(20, 100, 20, 32))


func _bounds(points: PackedVector2Array) -> Rect2:
	var box: Rect2 = Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		box = box.expand(point)
	return box


func _reserve(box: Rect2) -> void:
	for column in range(floori(box.position.x / COLUMN), floori(box.end.x / COLUMN) + 1):
		if not _clearance.has(column):
			_clearance[column] = []
		_clearance[column].append(Vector2(box.position.y, box.end.y))


func _protect_trace(start: Vector2, finish: Vector2) -> void:
	var left: Vector2 = start if start.x < finish.x else finish
	var right: Vector2 = finish if start.x < finish.x else start
	var slope: float = (right.y - left.y) / maxf(0.01, right.x - left.x)
	for column in range(floori(left.x / COLUMN), floori(right.x / COLUMN) + 1):
		var first: float = left.y + (maxf(column * COLUMN, left.x) - left.x) * slope
		var last: float = left.y + (minf((column + 1) * COLUMN, right.x) - left.x) * slope
		if not _clearance.has(column):
			_clearance[column] = []
		_clearance[column].append(Vector2(minf(first, last) - 100.0, maxf(first, last) + 12.0))


func _clear(box: Rect2) -> bool:
	for column in range(floori(box.position.x / COLUMN), floori(box.end.x / COLUMN) + 1):
		if _clearance.has(column):
			for band: Vector2 in _clearance[column]:
				if box.end.y >= band.x and box.position.y <= band.y:
					return false
	return true


func _index_face(outline: PackedVector2Array) -> void:
	var box: Rect2 = _bounds(outline)
	var first: Vector2i = Vector2i((box.position / FACE_CELL).floor())
	var last: Vector2i = Vector2i((box.end / FACE_CELL).floor())
	for row in range(first.y, last.y + 1):
		for column in range(first.x, last.x + 1):
			var key: Vector2i = Vector2i(column, row)
			if not _faces.has(key):
				_faces[key] = []
			_faces[key].append(outline)


func _inside_rock(point: Vector2) -> bool:
	var key: Vector2i = Vector2i((point / FACE_CELL).floor())
	if _faces.has(key):
		for face: PackedVector2Array in _faces[key]:
			if Geometry2D.is_point_in_polygon(point, face):
				return true
	return false


func _weather_edge(start: Vector2, finish: Vector2, cold: bool, rims: Dictionary[Vector2, Vector2]) -> void:
	var delta: Vector2 = finish - start
	var length: float = delta.length()
	if length < 3.0:
		return
	var side: bool = absf(delta.y) >= WALK_SLOPE * absf(delta.x)
	if not side and delta.x >= 0.0:
		return
	var outward: Vector2 = Vector2(delta.y, -delta.x) / length
	var start_dir: Vector2 = rims.get(start, outward).normalized()
	var end_dir: Vector2 = rims.get(finish, outward).normalized()
	if start_dir.dot(outward) < 0.6: start_dir = outward
	if end_dir.dot(outward) < 0.6: end_dir = outward
	var count: int = ceili(length / 19.0)
	for index in count:
		var first: Vector2 = start.lerp(finish, float(index) / count)
		var last: Vector2 = start.lerp(finish, float(index + 1) / count)
		var middle: Vector2 = first.lerp(last, 0.5)
		if _inside_rock(middle + outward * 2.0) or not _inside_rock(middle - outward * 2.0):
			continue
		_undercut(first, last, outward, cold, start_dir if index == 0 else outward, end_dir if index == count-1 else outward)


func _depth(point: Vector2) -> float:
	var phase: float = point.x + point.y * 0.27
	var fold: float = 0.5 + 0.32 * sin(phase * 0.025) + 0.18 * cos(phase * 0.061)
	return 9.0 + 49.0 * fold * fold + 8.0 * absf(sin(phase * 0.143))


func _rim_depth(point: Vector2) -> float:
	var grain: float = sin(point.x * 0.17 - point.y * 0.085) + cos(point.y * 0.14 + point.x * 0.071)
	return 4.0 + _depth(point) * 0.21 + 1.55 * grain


func _undercut(first: Vector2, last: Vector2, outward: Vector2, cold: bool, first_dir: Vector2, last_dir: Vector2) -> void:
	var middle: Vector2 = first.lerp(last, 0.5)
	var site: int = hash(Vector2i(middle.round()))
	var ink: Color = JADE_INK if cold else INK
	var first_depth: float = _rim_depth(first)
	var last_depth: float = _rim_depth(last)
	var toe: Vector2 = first + first_dir * first_depth
	var heel: Vector2 = last + last_dir * last_depth
	var outer: Rect2 = Rect2(first - outward * 2.0, Vector2.ZERO).expand(last - outward * 2.0)
	outer = outer.expand(toe + outward * 6.0).expand(heel + outward * 6.0)
	var exposed: bool = _clear(outer) and not _inside_rock(toe.lerp(heel, 0.5))
	if exposed:
		var back: Brush = _brush(middle, true)
		var base: Color = Color("abcddd") if cold else Color("ced9e5")
		var stone: Color = Color("819ebb") if cold else Color("879fbe")
		if _granite == null:
			base = Color("2a3c52")
			stone = Color("20354b")
		back.wash(first - outward * 2.0, last - outward * 2.0, heel, toe, base, Color(stone, 0.92))
		back.wash(toe, heel, heel + last_dir * 6.0, toe + first_dir * 6.0, Color(stone, 0.42), Color(stone, 0.0))
		if site % 3 == 0:
			var chip: Vector2 = toe.lerp(heel, 0.32) + outward * 5.0
			back.triangle(toe - outward * 2.0, heel, chip, Color(base, 0.56), Color(stone, 0.88))

	var inset: float = 13.0 + _depth(middle) * 0.27
	var inner_first: Vector2 = first - outward * inset
	var inner_last: Vector2 = last - outward * inset
	if not _inside_rock(inner_first.lerp(inner_last, 0.5)):
		return
	var inside: Rect2 = Rect2(inner_first, inner_last - inner_first).abs()
	for offset: float in [2.0 if exposed else -0.5, -3.5, -8.0]:
		var lip_first: Vector2 = first + outward * offset
		var lip_last: Vector2 = last + outward * offset
		if not _clear(inside.expand(lip_first).expand(lip_last).grow(1.5)):
			continue
		var face: Brush = _brush(middle)
		face.wash(lip_first, lip_last, inner_last, inner_first, Color(ink, 0.58), Color(ink, 0.0))
		var root: Vector2 = lip_first.lerp(lip_last, 0.38)
		if site % 3 != 0:
			var ridge: Vector2 = inner_last.lerp(lip_last, 0.36)
			face.triangle(lip_first, root, ridge, Color(ink, 0.48), Color(ink, 0.02))
			face.mark(root, ridge, 1.6, Color(JADE if cold else MOON, 0.17))
		if site % 17 == 0 and first.distance_to(last) > 8.0:
			_rng.seed = site
			_moss(face, root, (last - first).normalized(), cold)
			if exposed and outward.y > 0.15:
				_sprig(face, root, 1.0, cold, true)
		break


func _joint(contact: Vector2, cold: bool) -> void:
	var ink: Color = JADE_INK if cold else INK
	var previous: Vector2 = contact + Vector2.DOWN * 24.0
	var started: bool = false
	for index in range(1, 14):
		var height: float = contact.y + 24.0 + 16.0 * index
		var phase: float = contact.x * 0.041 + height * 0.074
		var next: Vector2 = Vector2(contact.x + 3.5 * sin(phase) + 2.0 * cos(phase * 2.3), height)
		var center: Vector2 = previous.lerp(next, 0.5)
		var span: Vector2 = Vector2.RIGHT * (11.0 + 0.19 * _depth(center))
		var box: Rect2 = Rect2(previous, next - previous).abs().grow_individual(span.x, 2.0, span.x, 2.0)
		if not _inside_rock(center - span) or not _inside_rock(center + span):
			break
		if _clear(box):
			started = true
			var face: Brush = _brush(center)
			var shade: Color = Color(ink, 0.54 + 0.12 * sin(phase))
			face.wash(previous, next, next - span, previous - span, shade, Color(ink, 0.0))
			face.wash(previous, next, next + span, previous + span, shade, Color(ink, 0.0))
			var flake: Vector2 = center + span * (0.72 if sin(phase) > 0.0 else -0.72)
			face.triangle(previous, next, flake, Color(ink, 0.50), Color(ink, 0.0))
			if sin(phase * 1.7) > 0.18:
				face.mark(previous, flake, 1.7, Color(JADE if cold else MOON, 0.21))
			if index == 3 and hash(contact) % 3 == 0:
				_rng.seed = hash(contact)
				_sprig(face, center, 1.0, cold, true)
		elif started:
			break
		previous = next


func _bank(contact: PackedVector2Array, cold: bool) -> void:
	var ink: Color = JADE_INK if cold else INK
	for index in range(1, contact.size()):
		var start: Vector2 = contact[index - 1]
		var finish: Vector2 = contact[index]
		var count: int = maxi(1, ceili(start.distance_to(finish) / 27.0))
		for part in count:
			var left: Vector2 = start.lerp(finish, float(part) / count)
			var right: Vector2 = start.lerp(finish, float(part + 1) / count)
			left.y += 35.0 + _depth(left) * 0.18
			right.y += 35.0 + _depth(right) * 0.18
			var at: Vector2 = left.lerp(right, 0.5)
			var chance: float = _rng.randf()
			var box: Rect2 = Rect2(left, right - left).abs()
			if not _clear(box.grow_individual(0, 0, 0, 16)) or not _inside_rock(at):
				continue
			var first_depth: float = 24.0 + _depth(left) * 0.83
			var last_depth: float = 24.0 + _depth(right) * 0.83
			var joint: bool = not _clear(box.grow_individual(0, 0, 0, maxf(first_depth, last_depth)))
			if joint:
				first_depth = 16.0
				last_depth = 16.0
			var brush: Brush = _brush(at)
			brush.wash(left, right, right + Vector2.DOWN * last_depth, left + Vector2.DOWN * first_depth,
				Color(ink, 0.54 if joint else 0.40), Color(ink, 0.0))
			if joint or chance > 0.25:
				continue
			_moss(brush, at, (right - left).normalized(), cold)
			if chance < 0.085:
				var side: float = -1.0 if right.y > left.y else 1.0
				if right.x < left.x:
					side = -side
				_sprig(brush, at + Vector2.DOWN * 10.0, side, cold, chance < 0.036)


func _sprig(brush: Brush, root: Vector2, side: float, cold: bool, hanging: bool) -> void:
	if hanging:
		if _clear(Rect2(root - Vector2(21, 1), Vector2(42, 105))):
			_vine(brush, root, cold)
	elif cold:
		if _clear(Rect2(root - Vector2(7, 0), Vector2(38, 54))):
			_crystals(brush, root)
	elif _clear(Rect2(root, Vector2(side * 82, 66)).abs().grow(8.0)):
		_pine(brush, root, side)


func _moss(brush: Brush, at: Vector2, along: Vector2, cold: bool) -> void:
	if not _clear(Rect2(at - Vector2(20, 11), Vector2(40, 50))):
		return
	var warmth: float = smoothstep(_summit_y, _foot_y, at.y)
	var moss: Color = Color("497878") if cold else Color("527172").lerp(Color("869465"), warmth)
	var fleck: Color = JADE if cold else MOON.lerp(GOLD, warmth * _rng.randf())
	var ink: Color = JADE_INK if cold else INK
	for _piece in _rng.randi_range(3, 6):
		var base: Vector2 = at + along * _rng.randf_range(-11.0, 11.0) + Vector2.DOWN * _rng.randf_range(4.0, 10.0)
		var width: float = _rng.randf_range(2.0, 6.5)
		var tip: Vector2 = base + Vector2(_rng.randf_range(-4.0, 4.0), _rng.randf_range(5.0, 17.0))
		brush.triangle(base - along * width, base + along * width, tip, Color(moss, 0.68), Color(ink, 0.14))
		brush.mark(base, base + along * width + Vector2.DOWN, 1.9, Color(fleck, 0.58))


func _vine(brush: Brush, root: Vector2, cold: bool) -> void:
	var leaf: Color = Color("549494") if cold else Color("658875")
	var vein: Color = JADE if cold else Color("cac38e")
	var step: float = _rng.randf_range(7.0, 12.0)
	var previous: Vector2 = root
	for index in range(1, 9):
		var point: Vector2 = root + Vector2(6.0 * sin(index * 0.83), step * index)
		var width: Vector2 = Vector2.RIGHT * (1.24 - index * 0.10)
		brush.wash(previous - width, previous + width, point + width, point - width, Color(leaf, 0.84), Color(leaf, 0.66))
		if index < 8 and index != 4:
			var side: float = 1.0 if index % 2 == 0 else -1.0
			var tip: Vector2 = point + Vector2(side * _rng.randf_range(6, 12), _rng.randf_range(6, 14))
			var middle: Vector2 = point.lerp(tip, 0.46)
			var across: Vector2 = Vector2(2.6 * side, -2.1)
			brush.wash(point, middle + across, tip, middle - across, Color(leaf, 0.91), Color(leaf, 0.42))
			brush.mark(point, tip, 1.35, Color(vein, 0.59))
		previous = point


func _pine(brush: Brush, root: Vector2, side: float) -> void:
	var bend: Vector2 = root + Vector2(16.0 * side, 24.0)
	var fork: Vector2 = bend + Vector2(21.0 * side, _rng.randf_range(6.0, 17.0))
	var tip: Vector2 = fork + Vector2(21.0 * side, -11.0)
	brush.mark(root, bend.lerp(fork, 0.18), 6.0, Color("192833"))
	brush.mark(bend, fork.lerp(tip, 0.22), 4.5, Color("304343"))
	brush.mark(root + Vector2.RIGHT * side, bend, 1.6, Color(GOLD, 0.48))
	for index in 3:
		var base: Vector2 = bend.lerp(fork, 0.5 * index)
		var hub: Vector2 = base + Vector2(side * 8.0, 14.0 if index == 1 else -9.0)
		if index == 2:
			hub = tip
		brush.mark(base, hub, 3.0, Color("445c57"))
		for _needle in 13:
			var angle: float = _rng.randf_range(-2.3, 0.55)
			var ray: Vector2 = Vector2(cos(angle) * side, sin(angle)) * _rng.randf_range(9.0, 22.0)
			var tint: Color = Color("244b52").lerp(Color("79aba5"), _rng.randf())
			brush.mark(hub, hub + ray, _rng.randf_range(1.1, 2.8), Color(tint, 0.87))
		brush.mark(hub, hub + Vector2(side * 14.0, -6.0), 1.4, Color(MOON, 0.70))


func _crystals(brush: Brush, root: Vector2) -> void:
	for index in 3:
		var base: Vector2 = root + Vector2(10.0 * index, 5.0)
		var tip: Vector2 = base + Vector2(_rng.randf_range(3.0, 9.0), _rng.randf_range(19.0, 47.0))
		var ridge: Vector2 = base + Vector2(1, 9)
		brush.triangle(base - Vector2(6, 0), ridge, tip, Color("224454c2"), Color("58899666"))
		brush.triangle(ridge, base + Vector2(5, 0), tip, Color(JADE, 0.65), Color(JADE, 0.16))
		brush.mark(ridge, tip, 1.4, Color(MOON, 0.66))
