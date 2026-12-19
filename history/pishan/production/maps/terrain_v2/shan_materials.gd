extends RefCounted
## Mountain presentation shared by the traced fallback and the baked terrain.
const ROCK = preload("res://assets/map/shan_materials/shan_rock.png")
const STEP = preload("res://assets/map/shan_materials/shan_step.png")
const PLANK = preload("res://assets/map/shan_materials/shan_plank.png")
const RELIEF = preload("res://assets/map/shan_materials/rock_relief.gdshader")
const ROCK_DETAIL = preload("res://assets/map/huashan-hd/stone-fill.png")
const ROAD = preload("res://assets/map/shan_materials/road_finish.gdshader")
# The repaired one-way deck runs immediately below the authored east foot bridge.
const EAST_FOOT_DECK := "repair_flight_017"
# The next flight carries the east stair's walkable contact.
const EAST_FOOT_STAIR := "repair_flight_018"
const SUMMIT_FACES := ["central_summit_upper", "central_summit_lower"]
const COURTYARD_FACES := ["central_lower_main", "central_lower_west", "repair_flight_001",
	"repair_flight_028", "repair_flight_054", "repair_landing_000", "repair_landing_001"]

# These silhouettes sit behind contact geometry and use map-image coordinates.
const RECESSED_FACES := {
	"EastStepRecess": [[1144,361],[1162,367],[1179,371],[1198,375],[1221,378],[1234,390],
		[1220,398],[1207,398],[1197,402],[1187,401],[1180,397],[1174,398],
		[1167,393],[1159,389],[1152,382]],
	"SummitRecess": [[994,112],[1001,108],[1005,106],[1009,107],[1014,105.5],[1027,110],
		[1040,110],[1044,114],[1045,118],
		[1046,127],[1043,134],[1042,145],[1036,151],[1033,163],[1024,175],
		[1016,180],[1001,159],[993,148]],
	"CentralFlanks": [[757,212],[768,202],[789,202],[797,219],[805,241],[815,258],
		[821,280],[819,294],[809,312],[815,332],[821,358],[827,374],[819,392],
		[818,413],[808,427],[808,457],[797,484],[799,501],[794,511],[788,509],
		[782,515],[777,510],[773,514],[768,507],[762,509],[757,501],[756,483],
		[749,463],[751,439],[743,420],[745,401],[739,378],[748,360],[744,344],
		[744,318],[739,296],[746,279],[745,257],[751,238]],
}

var _rock := ShaderMaterial.new()
var _seal := ShaderMaterial.new()
var _summit := ShaderMaterial.new()
var _ledge := ShaderMaterial.new()
var _east_recess := ShaderMaterial.new()
var _courtyard := ShaderMaterial.new()
var _central_flanks := ShaderMaterial.new()
var _step_road := ShaderMaterial.new()
var _plank_road := ShaderMaterial.new()

func _init() -> void:
	for material in [_rock, _seal, _summit, _ledge, _east_recess, _courtyard, _central_flanks]:
		material.shader = RELIEF
		material.set_shader_parameter("detail", ROCK_DETAIL)
	_seal.set_shader_parameter("relief_mode", 1)
	_summit.set_shader_parameter("relief_mode", 2)
	_ledge.set_shader_parameter("relief_mode", 3)
	_east_recess.set_shader_parameter("relief_mode", 4)
	_courtyard.set_shader_parameter("relief_mode", 5)
	_central_flanks.set_shader_parameter("relief_mode", 6)
	_step_road.shader = ROAD
	_step_road.set_shader_parameter("finish", STEP)
	_plank_road.shader = ROAD
	_plank_road.set_shader_parameter("finish", PLANK)
	_plank_road.set_shader_parameter("plank", true)

func paint_face(skin: Polygon2D, id: String, kind: String, surface: PackedVector2Array) -> void:
	var scale_uv := Vector2(1.48, 0.87)
	skin.texture = ROCK
	skin.modulate = Color("d3deea")
	if kind == "stair":
		# Trimmed stairs are part of the adjacent cliff. The walking stone
		# has its own contact strip above, so a second tread here reads as a
		# disconnected ramp. Share the continuous world-space cliff pattern.
		skin.material = _rock
	elif kind == "bridge" or id == EAST_FOOT_DECK:
		skin.texture = PLANK
		skin.modulate = Color("e2d5cc")
		scale_uv = Vector2(1.3, 2.9)
	else:
		skin.material = _summit if id in SUMMIT_FACES else _rock
	skin.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var uv := PackedVector2Array()
	for point in skin.polygon:
		var sample := point * scale_uv
		if skin.texture == PLANK:
			sample.y = (point.y - _deck_y(point.x, surface)) * scale_uv.y + 88.0
		uv.append(sample)
	skin.uv = uv

func paint_courtyard_face(skin: Polygon2D) -> void:
	skin.material = _courtyard
	skin.modulate = Color.WHITE

func paint_road(skin: Polygon2D, id: String) -> void:
	skin.material = _plank_road if id == EAST_FOOT_DECK else _step_road

func paint_split(split: Node2D) -> void:
	# The split owns these same nodes and switches their visibility. Keeping the
	# material on the original fills also keeps the fissure and its contacts clear.
	var approach: PackedVector2Array = split.host._world_polygon(split.spec.approach)
	for node in split.get_children():
		if node is Polygon2D:
			if node.polygon != approach:
				node.polygon = _weather_seal_heel(node.polygon, split.host.map_scale)
			paint_face(node, "", "rock", PackedVector2Array())
			node.material = _ledge if node.polygon == approach else _seal
	# Keep the split indicator readable while reducing the flat blue bar over the rock.
	split.seam.self_modulate = Color(0.76, 0.90, 1.0, 0.58)
	var seam_fade := Gradient.new()
	seam_fade.set_color(0, split.seam.default_color)
	seam_fade.add_point(0.86, split.seam.default_color)
	seam_fade.set_color(2, Color(split.seam.default_color, 0.0))
	split.seam.gradient = seam_fade

func add_recessed_faces(split: Node2D) -> void:
	var host: Node2D = split.host
	for face_name in RECESSED_FACES:
		var outline: PackedVector2Array = host._world_polygon(RECESSED_FACES[face_name])
		if face_name != "CentralFlanks":
			_add_recess(host, face_name, outline)
			continue
		var shut := _add_recess(host, "CentralFlanksClosed", outline)
		split.closed_art.append(shut)
		for piece in Geometry2D.clip_polygons(outline, split.cut):
			var flank := _add_recess(host, "CentralFlanksOpen", piece)
			flank.hide()
			split.open_art.append(flank)

func _add_recess(host: Node2D, label: String, outline: PackedVector2Array) -> Polygon2D:
	var face := Polygon2D.new()
	face.name = label
	face.polygon = outline
	face.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	paint_face(face, "", "rock", PackedVector2Array())
	face.modulate = Color("8ca4c2")
	if label == "EastStepRecess":
		face.material = _east_recess
		face.modulate = Color.WHITE
	face.antialiased = true
	if label.begins_with("CentralFlanks"):
		face.material = _central_flanks
	face.z_index = -3
	host.add_child(face)
	return face

static func _weather_seal_heel(outline: PackedVector2Array, scale_value: float) -> PackedVector2Array:
	# Only the overhanging underside changes. Use the same weathering profile
	# for both clipped halves so opening the shaft doesn't move their rock toes.
	var heel := 504.0 * scale_value
	var result := PackedVector2Array()
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if not is_equal_approx(a.y, heel):
			result.append(a)
			continue
		result.append(a - Vector2(0, _heel_inset(a.x / scale_value) * scale_value))
		if not is_equal_approx(b.y, heel):
			continue
		var steps := maxi(1, ceili(absf(b.x - a.x) / (2.0 * scale_value)))
		for j in range(1, steps):
			var point := a.lerp(b, float(j) / steps)
			result.append(point - Vector2(0, _heel_inset(point.x / scale_value) * scale_value))
	if Geometry2D.triangulate_polygon(result).is_empty():
		return outline
	# The open pieces meet the slanted channel edge. Keep the shaped heel on
	# their side of that edge even where raising a vertex would cross it.
	var trimmed := Geometry2D.intersect_polygons(outline, result)
	return trimmed[0] if trimmed.size() == 1 else outline

static func _heel_inset(x: float) -> float:
	return 1.6 + 0.95 * sin(x * 0.51) + 0.6 * cos(x * 1.16)

static func _deck_y(x: float, surface: PackedVector2Array) -> float:
	if surface.is_empty():
		return 0.0
	for i in range(1, surface.size()):
		var a := surface[i - 1]
		var b := surface[i]
		if x >= minf(a.x, b.x) and x <= maxf(a.x, b.x) and not is_equal_approx(a.x, b.x):
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return surface[0].y if absf(x - surface[0].x) < absf(x - surface[-1].x) else surface[-1].y
