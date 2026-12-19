extends Node2D

const STONE := preload("res://maps/terrain_v2/moon_ledge.gd")
const VEINS = preload("res://maps/lotus/veins.gd")
const CHAMBERS = preload("res://maps/lotus/chambers.gd")
const GRANITE: Texture2D = preload("res://assets/map/huashan-hd/stone-fill.png")
const MOSS: Texture2D = preload("res://assets/map/huashan-hd/path-strip.png")
const FUNGUS: Texture2D = preload("res://assets/map/youming-08/cold-fungus.png")

const CANVAS: Vector2 = Vector2(1280, 720)
const FLOATING_DEPTH: float = 90.0
const CONTACT_ROW: float = 28.0
const STANDING_CLEARANCE: Vector2 = Vector2(17 + 5, 76 + 20)
const PALETTES: Dictionary = {
	"jade": {"rock": Color("87c4bf"), "moss": Color("ade4d0"), "rim": Color("bff5db")},
	"dawn": {"rock": Color("b3b3b4"), "moss": Color("ffd695"), "rim": Color("ffe3a1")},
	"kiln": {"rock": Color("c49088"), "moss": Color("ec9d6b"), "rim": Color("ffcd86")},
	"abyss": {"rock": Color("a489ca"), "moss": Color("b69ed9"), "rim": Color("e2d8ff")},
	"heaven": {"rock": Color("96bfea"), "moss": Color("c0dcff"), "rim": Color("e4f8ff")},
}

var _room: String = ""
var _art: String = ""
var _land: Array[Rect2] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED


func build(key: String) -> void:
	if key == _room:
		return
	_room = key
	_land.clear()
	if VEINS.ROOMS.has(key) and CHAMBERS.LAYOUT.has(key):
		_art = VEINS.ROOMS[key].art
		for ledge: Array in CHAMBERS.LAYOUT[key].land:
			_land.append(Rect2(ledge[0], ledge[1], ledge[2], ledge[3]))
	queue_redraw()


func _draw() -> void:
	if _land.is_empty():
		return
	var palette: Dictionary = PALETTES[_art]
	for slab: Rect2 in _land:
		var variant:=absi(hash([_room, slab.position]))
		_rng.seed = variant
		draw_set_transform(slab.position, 0.0)
		var over_gate:=_room == "fern" and int(slab.position.x)==170
		var outline: PackedVector2Array
		if slab.size.y < FLOATING_DEPTH:
			outline = _island(slab.size)
		else:
			outline = _foundation(slab)
		if slab.size.y>=FLOATING_DEPTH:_paint_rock(outline, slab.size, palette)
		STONE.cave(self,slab.size,_art,variant,slab.size.y<FLOATING_DEPTH,over_gate)
		# Small ledges already carry painted moss and leaves. Keep large
		# foundations detailed, with an occasional quiet stretch between.
		if slab.size.y>=FLOATING_DEPTH and variant%3!=0:
			_details(slab, outline)
		draw_set_transform(slab.position, 0.0)
	draw_set_transform(Vector2.ZERO, 0.0)


func _island(size: Vector2) -> PackedVector2Array:
	var width: float = size.x
	var points: PackedVector2Array = PackedVector2Array([
		Vector2.ZERO, Vector2(width, 0), Vector2(width - 1.5, 8)
	])
	var count: int = maxi(3, roundi(width / _rng.randf_range(30.0, 48.0)))
	var keel: int = _rng.randi_range(1, count - 2)
	var pitch: float = (width - 6.0) / count
	var shelf: float = minf(19.0, size.y * 0.46)
	var right: float = width - 3.0
	for index in count:
		var left: float = 3.0 + (count - index - 1) * pitch
		if index < count - 1:
			left += pitch * _rng.randf_range(-0.2, 0.2)
		var drop: float = lerpf(shelf, size.y, _rng.randf_range(0.23, 0.84))
		if index == keel:
			drop = size.y
		elif index == 0 or index == count - 1:
			drop = lerpf(shelf, drop, 0.58)
		var tip: float = lerpf(left, right, _rng.randf_range(0.24, 0.72))
		points.append(Vector2(right, lerpf(shelf, drop, _rng.randf_range(0.12, 0.64))))
		points.append(Vector2(lerpf(tip, right, 0.33), lerpf(shelf, drop, _rng.randf_range(0.6, 0.98))))
		points.append(Vector2(tip, drop))
		points.append(Vector2(lerpf(left, tip, 0.24), lerpf(shelf, drop, _rng.randf_range(0.16, 0.82))))
		right = left
	points.append(Vector2(1.5, 7))
	return points


func _foundation(slab: Rect2) -> PackedVector2Array:
	var width: float = slab.size.x
	var height: float = CANVAS.y - slab.position.y + 1.0
	var foot_left: float = 0.0
	var foot_right: float = width
	var recess: float = 135.0
	for lower: Rect2 in _land:
		if lower.position.y <= slab.position.y or lower.end.x + STANDING_CLEARANCE.x <= slab.position.x:
			continue
		if lower.position.x - STANDING_CLEARANCE.x >= slab.end.x:
			continue
		recess = minf(recess, lower.position.y - slab.position.y - STANDING_CLEARANCE.y)
		if lower.end.x < slab.get_center().x:
			foot_left = maxf(foot_left, lower.end.x - slab.position.x + STANDING_CLEARANCE.x)
		elif lower.position.x > slab.get_center().x:
			foot_right = minf(foot_right, lower.position.x - slab.position.x - STANDING_CLEARANCE.x)
	var points: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2(width, 0)])
	var left: PackedVector2Array = PackedVector2Array()
	var shoulder: float = minf(height, slab.size.y) * _rng.randf_range(0.38, 0.62)
	var taper: float = minf(width * 0.19, 49.0)
	var west: float = 0.0
	var east: float = 0.0
	var level: float = 6.0
	while true:
		var pinch: float = minf(1.0, level / shoulder)
		var cut: float = smoothstep(0.0, maxf(1.0, recess), level)
		if slab.position.x >= 0.0:
			west = lerpf(west, taper * pinch * _rng.randf(), _rng.randf_range(0.28, 0.83))
		if slab.end.x <= CANVAS.x:
			east = lerpf(east, taper * pinch * _rng.randf(), _rng.randf_range(0.28, 0.83))
		left.append(Vector2(foot_left * cut + west, level))
		points.append(Vector2(width + (foot_right - width) * cut - east, level))
		if level >= height:
			break
		level = minf(height, level + _rng.randf_range(5.0, 27.0))
	left.reverse()
	points.append_array(left)
	return points


func _paint_rock(points: PackedVector2Array, size: Vector2, palette: Dictionary) -> void:
	var rock: Color = palette.rock
	var moss: Color = palette.moss
	var stone_uv: PackedVector2Array = PackedVector2Array()
	var moss_uv: PackedVector2Array = PackedVector2Array()
	var shades: PackedColorArray = PackedColorArray()
	var lip: PackedColorArray = PackedColorArray()
	var scale_rock: Vector2 = Vector2(_rng.randf_range(685, 960), _rng.randf_range(510, 760))
	var offset: Vector2 = Vector2(_rng.randf() * (1.0 - size.x / scale_rock.x), _rng.randf_range(0, 0.16))
	var span: float = minf(1.0, size.x / _rng.randf_range(445.0, 695.0))
	var start: float = _rng.randf() * (1.0 - span)
	if _rng.randf() < 0.5:
		start += span
		span = -span
	var crest: float = CONTACT_ROW / MOSS.get_height()
	var skirt: float = minf(size.y * _rng.randf_range(0.8, 1.15), _rng.randf_range(83, 132))
	for point: Vector2 in points:
		stone_uv.append(offset + point / scale_rock)
		moss_uv.append(Vector2(start + point.x / size.x * span, crest + point.y / skirt * (1.0 - crest)))
		var shade: float = minf(1.0, point.y / minf(size.y, 240.0))
		shades.append(rock.lightened(0.12).darkened(shade * 0.46))
		lip.append(moss.darkened(minf(0.52, point.y / skirt * 0.56)))
	draw_polygon(points, shades, stone_uv, GRANITE)
	# The cliff top is now painted once, with the side ledge atlas.
	for index in range(2, points.size()):
		var start_cut: Vector2 = points[index - 1]
		var end_cut: Vector2 = points[index]
		if _rng.randf() > 0.33 or end_cut.y == start_cut.y:
			continue
		var edge: Vector2 = start_cut.lerp(end_cut, 0.54)
		var normal: Vector2 = (end_cut - start_cut).orthogonal().normalized()
		var chip: Vector2 = edge - normal * _rng.randf_range(3.0, 10.0)
		if chip.y < 2.0 or chip.x < 0.0 or chip.x > size.x:
			continue
		draw_polygon(PackedVector2Array([start_cut, end_cut, chip]), PackedColorArray([
			Color(rock, 0.04), Color(moss, _rng.randf_range(0.12, 0.32)), Color(rock, 0.0)
		]))


func _contact_light(width: float, light: Color) -> void:
	draw_rect(Rect2(0, 0, width, 1.6), Color(light, 0.79))
	var cursor: float = 0.0
	while cursor < width - 4.0:
		var end: float = minf(width, cursor + _rng.randf_range(8.0, 43.0))
		var split: float = lerpf(cursor, end, _rng.randf_range(0.18, 0.84))
		var tint: Color = light.lerp(Color("fff4ce"), _rng.randf_range(0.0, 0.62))
		draw_colored_polygon(PackedVector2Array([
			Vector2(cursor, 0), Vector2(end, 0), Vector2(split, _rng.randf_range(1.5, 3.5))
		]), Color(tint, _rng.randf_range(0.50, 0.95)))
		cursor = end + _rng.randf_range(4.0, 26.0)


func _details(slab: Rect2, outline: PackedVector2Array) -> void:
	var floating: bool = slab.size.y < FLOATING_DEPTH
	var count: int = 1 if floating else maxi(1, roundi(slab.size.x / 194.0))
	var pitch: float = slab.size.x / count
	var primary: int = _rng.randi_range(0, count - 1)
	for slot in count:
		var span: float = pitch * _rng.randf_range(0.75, 0.91)
		var depth: float = minf(slab.size.y, _rng.randf_range(76.0, 125.0))
		var center: float = pitch * (slot + _rng.randf_range(0.42, 0.58))
		var facing: float = -1.0 if _rng.randf() < 0.5 else 1.0
		var anchor: float = span * _rng.randf_range(0.08, 0.22)
		var featured: bool = slot == primary
		if floating:
			center = pitch * 0.5
			for vertex: Vector2 in outline:
				if vertex.y == slab.size.y:
					facing = -1.0 if vertex.x < center else 1.0
					anchor = absf(vertex.x - center)
					break
			featured = _rng.randf() > 0.33
		draw_set_transform(slab.position + Vector2(center, 0), 0.0, Vector2(facing, 1))
		match _art:
			"jade":
				_jade(span, depth, featured)
			"dawn":
				_pine(span, depth, anchor, featured)
			"kiln":
				_bronze(span, depth, anchor, featured)
			"abyss":
				_mycelium(span, depth, featured)
			"heaven":
				_cloud(span, depth, featured)


func _flick(base: Vector2, tip: Vector2, radius: float, tint: Color) -> void:
	var wing: Vector2 = (tip - base).orthogonal().normalized() * radius
	var middle: Vector2 = base.lerp(tip, 0.38)
	draw_colored_polygon(PackedVector2Array([base, middle + wing, tip, middle - wing * 0.64]), tint)


func _jade(span: float, depth: float, featured: bool) -> void:
	var root: float = -span * _rng.randf_range(0.10, 0.27)
	for _blade in _rng.randi_range(6, 11):
		var reach: float = _rng.randf_range(-15, 16)
		var tip: Vector2 = Vector2(root + reach, -_rng.randf_range(3.0, 11.0))
		var green: Color = Color("244846").lerp(Color("96cf88"), _rng.randf())
		_flick(Vector2(root + reach * 0.4, 2), tip, _rng.randf_range(0.9, 2.1), green)
	var strands: int = 2 if featured else 1
	for strand in strands:
		var anchor: float = root if strand == 0 else root + _rng.randf_range(12, 41)
		var drop: float = depth * _rng.randf_range(0.64, 0.92) * (1.0 - strand * 0.38)
		if not featured:
			drop *= 0.57
		var sway: float = _rng.randf_range(-12, 12)
		var steps: int = maxi(3, roundi(drop / 7.5))
		var stem: PackedVector2Array = PackedVector2Array()
		for index in range(steps + 1):
			var ratio: float = float(index) / steps
			var bend: float = sway * ratio + sin(ratio * 6.0 + strand) * 3.2
			stem.append(Vector2(anchor + bend, lerpf(5.0, drop, ratio)))
		draw_polyline(stem, Color("193b3c"), 2.5, true)
		draw_polyline(stem, Color("77aa87"), 0.85, true)
		for index in steps:
			var shoot: float = _rng.randf_range(4, 9) * (-1.0 if index % 2 == 1 else 1.0)
			var leaf: Vector2 = stem[index] + Vector2(shoot, _rng.randf_range(3, 7))
			var tint: Color = Color("266856").lerp(Color("9cc58b"), _rng.randf())
			_flick(stem[index], leaf, _rng.randf_range(1.4, 3.1), tint)


func _pine(span: float, depth: float, anchor: float, featured: bool) -> void:
	for _leaf in _rng.randi_range(3, 6):
		var leaf: Vector2 = Vector2(span * _rng.randf_range(0.07, 0.39), _rng.randf_range(-3, 11))
		var gold: Color = Color("b67037").lerp(Color("ffda74"), _rng.randf())
		_flick(leaf, leaf + Vector2(_rng.randf_range(5, 10), _rng.randf_range(-6, 2)), 2.1, gold)
	if not featured:
		return
	var crown: Vector2 = Vector2(-span * _rng.randf_range(0.17, 0.31), _rng.randf_range(-3.5, 2.5))
	var elbow: Vector2 = Vector2(-span * 0.06, depth * _rng.randf_range(0.23, 0.31))
	var twig: Vector2 = Vector2(span * _rng.randf_range(0.06, 0.17), depth * 0.13)
	var trunk: PackedVector2Array = PackedVector2Array([
		Vector2(anchor, depth * 0.61), Vector2(anchor * 0.65, depth * 0.32),
		elbow, Vector2(crown.x + 7, depth * 0.16), crown
	])
	draw_polyline(trunk, Color("151e25"), 5.0, true)
	draw_polyline(trunk, Color("916445"), 1.7, true)
	draw_polyline(PackedVector2Array([elbow, twig + Vector2(-9, 1), twig]), Color("483729"), 2.5, true)
	for branch: Vector2 in [crown, twig, elbow + Vector2(-11, 1)]:
		var spread: float = _rng.randf_range(12, 22)
		var fan: PackedVector2Array = PackedVector2Array([branch + Vector2(-spread, 0)])
		for index in 13:
			var offset: float = (index - 6.0) / 7.0
			var rise: float = (1.0 - offset * offset) * _rng.randf_range(3.0, 8.0)
			fan.append(branch + Vector2(spread * offset, -rise))
		fan.append(branch + Vector2(spread, 0))
		fan.append(branch + Vector2(-2, 3))
		draw_colored_polygon(fan, Color("25443c"))
		draw_polyline(fan.slice(1, 13), Color("9baf67"), 1.0, true)
		_flick(branch - Vector2(spread, 2), branch + Vector2(spread, -1), 2.2, Color("527258"))


func _bronze(span: float, depth: float, anchor: float, featured: bool) -> void:
	var recess: float = _rng.randf_range(0.24, 0.39)
	var patina: PackedVector2Array = PackedVector2Array([
		Vector2(-span * recess, 10), Vector2(-24, 10), Vector2(-18, 16), Vector2(-7, 16),
		Vector2(-7, 10), Vector2(-13, 10), Vector2(-13, 12), Vector2(-10, 12)
	])
	draw_polyline(patina, Color("371d1b"), 4.0, true)
	draw_polyline(patina, Color("be804a"), 1.5, true)
	if not featured:
		draw_line(Vector2(-17, 8), Vector2(span * 0.21, 8), Color("9c6139"), 1.3, true)
		return
	var split: Vector2 = Vector2(anchor - 4, depth * _rng.randf_range(0.32, 0.44))
	var fissure: PackedVector2Array = PackedVector2Array([
		Vector2(anchor + _rng.randf_range(9, 17), 6), Vector2(anchor + 4, split.y * 0.71), split,
		Vector2(anchor + 1, depth * 0.54), Vector2(anchor, depth * _rng.randf_range(0.65, 0.81))
	])
	draw_polyline(fissure, Color("b0381c40"), 6.0, true)
	draw_polyline(fissure, Color("b64927"), 1.6, true)
	_flick(split, fissure[1], 1.5, Color("ffcd69"))
	_flick(split, split + Vector2(-12, -4), 1.2, Color("ec6730"))
	_flick(fissure[3], split, 1.6, Color("ff8836"))


func _mycelium(span: float, depth: float, featured: bool) -> void:
	var height: float = depth * _rng.randf_range(0.54, 0.85)
	var patch: Rect2 = Rect2(-span * 0.12 - height * 0.46, 5, height * 0.92, height)
	draw_texture_rect(FUNGUS, patch, false, Color("d1c6eb"))
	var origin: Vector2 = Vector2(span * _rng.randf_range(0.11, 0.24), 9)
	for strand in 3:
		var halfway: Vector2 = Vector2(span * _rng.randf_range(-0.06, 0.05), depth * (0.15 + strand * 0.08))
		var thread: PackedVector2Array = PackedVector2Array([
			patch.get_center(), halfway, halfway + Vector2(6, 1), origin + Vector2(strand * 4, 0)
		])
		draw_polyline(thread, Color("c79ddc7a"), 0.9, true)
	if not featured:
		return
	var length: float = minf(depth * 0.39, 31.0)
	for shard in _rng.randi_range(2, 4):
		var base: Vector2 = origin + Vector2(shard * 5, _rng.randf_range(-1.0, 6.0))
		var drop: float = length if shard == 1 else length * _rng.randf_range(0.41, 0.69)
		var tip: Vector2 = base + Vector2(_rng.randf_range(-6, 6), drop)
		var facet: Vector2 = base.lerp(tip, 0.36)
		draw_polygon(PackedVector2Array([base, facet + Vector2(4, 0), tip, facet - Vector2(4, 0)]),
			PackedColorArray([Color("4e2349"), Color("712647"), Color("e77397"), Color("c74970")]))
		draw_line(facet - Vector2(3, 0), tip, Color("ffc2cfad"), 0.85, true)


func _cloud(span: float, depth: float, featured: bool) -> void:
	var curl: Vector2 = Vector2(span * _rng.randf_range(0.03, 0.23), depth * _rng.randf_range(0.38, 0.61))
	var radius: float = minf(depth * 0.21, _rng.randf_range(9, 19))
	var mist: PackedVector2Array = PackedVector2Array()
	var tail: Vector2 = Vector2(-span * 0.45, curl.y - radius * _rng.randf_range(-0.36, 0.72))
	var base: Vector2 = curl + Vector2(0, radius)
	for index in 10:
		mist.append(tail.bezier_interpolate(tail + Vector2(span * 0.24, -5),
			base - Vector2(span * 0.26, 0), base, index * 0.1))
	if featured:
		for index in 21:
			var angle: float = index * 0.39
			mist.append(curl + Vector2(sin(angle), cos(angle)) * radius * (1.0 - index * 0.043))
	else:
		mist.append(base)
		mist.append(base + Vector2(span * 0.21, -3))
	draw_polyline(mist, Color("83b5d63b"), radius * 0.55, true)
	draw_polyline(mist, Color("cbecf2aa"), 1.2, true)
	_flick(tail + Vector2(3, 4), base + Vector2(-8, 5), 2.4, Color("adccdd85"))
	_flick(curl + Vector2(3, -radius), Vector2(span * 0.42, curl.y - radius - 5), 1.4, Color("ffe5b79c"))
