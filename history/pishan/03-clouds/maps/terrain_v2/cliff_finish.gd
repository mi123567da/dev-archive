extends Node2D

const CHUNK_SIZE: float = 704.0
const COLUMN: float = 16.0
const FACE_CELL: float = 192.0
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

	func bake(key: Vector3i) -> MeshInstance2D:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		var surface: ArrayMesh = ArrayMesh.new()
		surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var chunk: MeshInstance2D = MeshInstance2D.new()
		chunk.name = "Cliff_%d_%d_%d" % [key.x, key.y, key.z]
		chunk.position = origin
		chunk.z_index = key.z
		chunk.mesh = surface
		return chunk


var _brushes: Dictionary[Vector3i, Brush] = {}
var _clearance: Dictionary[int, Array] = {}
var _faces: Dictionary[Vector2i, Array] = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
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
	var regions: Dictionary[String, bool] = {}
	var roads: Dictionary[String, PackedVector2Array] = {}
	for solid: Dictionary in data.get("solids", []):
		var id: String = String(solid.id)
		var body: StaticBody2D = bodies.get(id) as StaticBody2D
		if body == null or body is AnimatableBody2D:
			continue
		var kind: String = String(solid.kind)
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
		if edge.z > edge.x and not roads.has(edges[edge]) and absf(edge.w - edge.y) < 1.3 * (edge.z - edge.x):
			_protect_trace(Vector2(edge.x, edge.y), Vector2(edge.z, edge.w))
	for edge: Vector4 in edges:
		var id: String = edges[edge]
		if regions.has(id):
			_weather_edge(Vector2(edge.x, edge.y), Vector2(edge.z, edge.w), regions[id])
	for id: String in roads:
		if active.has(id):
			_rng.seed = id.hash() ^ 0x4D6F7373
			_bank(roads[id], regions[id])
	for key: Vector3i in _brushes:
		var brush: Brush = _brushes[key]
		if not brush.vertices.is_empty():
			add_child(brush.bake(key))
	_brushes.clear()
	_clearance.clear()
	_faces.clear()


func _brush(point: Vector2, behind: bool = false) -> Brush:
	var key: Vector3i = Vector3i(floori(point.x / CHUNK_SIZE), floori(point.y / CHUNK_SIZE), -3 if behind else 0)
	if not _brushes.has(key):
		_brushes[key] = Brush.new(Vector2(key.x, key.y) * CHUNK_SIZE)
	return _brushes[key]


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


func _weather_edge(start: Vector2, finish: Vector2, cold: bool) -> void:
	var delta: Vector2 = finish - start
	var length: float = delta.length()
	if length < 3.0:
		return
	var outward: Vector2 = Vector2(delta.y, -delta.x) / length
	var side: bool = absf(outward.x) > 0.86
	if outward.y < 0.0 or (side and length < 32.0):
		return
	var count: int = ceili(length / (80.0 if side else 32.0))
	for index in count:
		var first: Vector2 = start.lerp(finish, float(index) / count)
		var last: Vector2 = start.lerp(finish, float(index + 1) / count)
		var middle: Vector2 = first.lerp(last, 0.5)
		if _inside_rock(middle + outward * 3.0):
			continue
		if side:
			_corner(first, last, signf(outward.x), cold)
		else:
			_undercut(first, last, cold)


func _depth(point: Vector2) -> float:
	var phase: float = point.x + point.y * 0.27
	var fold: float = 0.5 + 0.32 * sin(phase * 0.025) + 0.18 * cos(phase * 0.061)
	return 9.0 + 49.0 * fold * fold + 8.0 * absf(sin(phase * 0.143))


func _undercut(first: Vector2, last: Vector2, cold: bool) -> void:
	var first_depth: float = _depth(first)
	var last_depth: float = _depth(last)
	var box: Rect2 = Rect2(first, last - first).abs()
	if not _clear(box.grow_individual(0, 4, 0, maxf(first_depth, last_depth))):
		return
	var middle: Vector2 = first.lerp(last, 0.5)
	var ink: Color = JADE_INK if cold else INK
	var stone: Color = Color("354660") if cold else Color("334958")
	var toe: Vector2 = first + Vector2.DOWN * first_depth
	var heel: Vector2 = last + Vector2.DOWN * last_depth
	var back: Brush = _brush(middle, true)
	back.wash(first + Vector2.UP * 4.0, last + Vector2.UP * 4.0, heel, toe, Color(ink, 0.98), Color(stone, 0.71))
	if absf(last_depth - first_depth) > 7.0:
		back.triangle(first, last, heel if last_depth > first_depth else toe, Color(ink, 0.06), Color(ink, 0.54))
	var inset: float = 16.0 + maxf(first_depth, last_depth) * 0.52
	if not _clear(box.grow_individual(0, inset, 0, 0)) or not _inside_rock(middle + Vector2.UP * inset):
		return
	var face: Brush = _brush(middle)
	face.wash(first, last, last + Vector2.UP * inset, first + Vector2.UP * inset, Color(ink, 0.68), Color(ink, 0.0))
	if first_depth > last_depth + 11.0:
		face.mark(first, middle + Vector2.UP * inset, 4.0, Color(JADE if cold else MOON, 0.20))


func _corner(first: Vector2, last: Vector2, side: float, cold: bool) -> void:
	var top: Vector2 = first if first.y < last.y else last
	var bottom: Vector2 = last if first.y < last.y else first
	var center: Vector2 = top.lerp(bottom, 0.5)
	var spread: float = 11.0 + _depth(center) * 0.52
	var box: Rect2 = Rect2(top, bottom - top).abs().grow_individual(spread, 2, spread, 2)
	if not _clear(box):
		top = top.lerp(bottom, 0.46)
		if not _clear(Rect2(top, bottom - top).abs().grow_individual(spread, 2, spread, 2)):
			return
		center = top.lerp(bottom, 0.5)
		spread *= 0.56
	var ledge: Vector2 = top.lerp(bottom, 0.44 + 0.16 * sin(center.y * 0.047)) + Vector2(side * spread, 0)
	var chip: Vector2 = bottom + Vector2(side * spread * 0.44, -7)
	var split: Vector2 = center - Vector2(side * spread * 0.72, 0)
	var back: Brush = _brush(center, true)
	var ink: Color = JADE_INK if cold else INK
	var frost: Color = JADE if cold else MOON
	back.wash(top, ledge, chip, bottom, Color("3c5666e6") if cold else Color("394958eb"), Color(ink, 0.87))
	back.triangle(ledge, chip, bottom, Color(ink, 0.62), Color(ink, 0.15))
	var face: Brush = _brush(center)
	if _inside_rock(split):
		face.triangle(top, bottom, split, Color(ink, 0.64), Color(ink, 0.0))
		face.mark(top.lerp(split, 0.15), split, 2.4, Color(frost, 0.32))
		face.mark(split, bottom, 3.6, Color(ink, 0.58))
	var site: int = hash(Vector2i(center.round()))
	if site % 13 == 0:
		_rng.seed = site
		_sprig(face, center.lerp(ledge, 0.52), side, cold, cold or site % 3 == 0)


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
