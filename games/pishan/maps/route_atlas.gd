extends Control

const INK := Color("07151f")
const IVORY := Color("fff1d5")
const GOLD := Color("ffcd69")
const JADE := Color("87d6b1")
const CYAN := Color("80ffff")
const VIOLET := Color("d5b5ff")
const MUTED := Color("abc2cf")
const RIM := Color("385260")
const TAG_OFFSETS := {
	"spawn": Vector2(-107, 26), "bow": Vector2(-174, -60),
	"forge": Vector2(68, -1), "mother_mid": Vector2(20, -76),
	"summit": Vector2(33, -10), "upper_portal": Vector2(32, -5),
	"underworld_portal": Vector2(-117, -78), "soul": Vector2(32, -14)
}

var _map: Node2D
var _projection: Transform2D
var _pins: Dictionary[String, Vector2] = {}
var _tags: Dictionary[String, Rect2] = {}
var _target := ""
var _hover := ""
var _here := Vector2.ZERO
var _track := Curve2D.new()
var _length := 0.0
var _phase := 0.0
var _branches := Node2D.new()
var _flow := Node2D.new()
var _beacons := Node2D.new()
var _plate := StyleBoxFlat.new()

func configure(host: Node2D) -> void:
	_map = host
	_projection = host.overview.transform
	name = "RouteAtlas"
	size = Vector2(1280, 720)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 2
	host.overview_panel.add_child(self)
	_plate.bg_color = Color("081622f5")
	_plate.set_border_width_all(1)
	_plate.set_corner_radius_all(5)
	_branches.z_index = -2
	_branches.draw.connect(_draw_branches)
	add_child(_branches)
	_flow.z_index = -1
	_flow.draw.connect(_draw_flow)
	add_child(_flow)
	_beacons.z_index = 2
	_beacons.draw.connect(_draw_beacons)
	add_child(_beacons)
	var status: Label = host.central_split.overview_status
	status.reparent(self, false)
	status.add_theme_font_size_override("font_size", 14)
	status.position = Vector2(1051, 603)
	status.size = Vector2(204, 32)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for key: String in host.landmarks:
		var point: Vector2 = host.landmarks[key]
		_pins[key] = _projection * point
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()

func _sync_visibility() -> void:
	set_process(is_visible_in_tree())
	if is_visible_in_tree():
		queue_redraw()
	else:
		_hover = ""

func refresh(destination: String, points: PackedVector2Array) -> void:
	_target = destination
	var feet: Vector2 = _map.overview_dot.position
	_here = _projection * feet
	_hover = ""
	_phase = 0.0
	var font := get_theme_font(&"font", &"Label")
	for key: String in _pins:
		var offset: Vector2 = TAG_OFFSETS.get(key, Vector2(27, -16))
		var width := ceilf(font.get_string_size(_title(key), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x) + 42.0
		var pin: Vector2 = _pins[key]
		var tag := Rect2((pin + offset).round(), Vector2(width, 33))
		if tag.grow(15).has_point(_here):
			if key == "forge":
				tag.position = (pin + Vector2(-50, 77)).round()
			else:
				tag.position.y += -48.0 if _here.y >= tag.get_center().y else 48.0
		_tags[key] = tag
	_track.clear_points()
	_length = 0.0
	if points.size() > 1:
		var route: PackedVector2Array = _projection * points
		_track.bake_interval = 2.0
		_track.add_point(route[0])
		for index in range(1, route.size() - 1):
			var corner := route[index]
			var radius := minf(5.0, minf(corner.distance_to(route[index - 1]), corner.distance_to(route[index + 1])) * 0.25)
			var entry := corner.move_toward(route[index - 1], radius)
			var exit := corner.move_toward(route[index + 1], radius)
			_track.add_point(entry, Vector2.ZERO, (corner - entry) * 0.67)
			_track.add_point(exit, (corner - exit) * 0.67)
		_track.add_point(route[-1])
		_length = _track.get_baked_length()
	_flow.queue_redraw()
	_beacons.queue_redraw()
	queue_redraw()

func _process(delta: float) -> void:
	_phase = fposmod(_phase + delta * 0.56, 1.0)
	var hovered := ""
	if _map.controls.active_device == "keyboard":
		var cursor := get_local_mouse_position()
		for key: String in _tags:
			if _tags[key].has_point(cursor) or _pins[key].distance_squared_to(cursor) <= 324.0:
				hovered = key
				break
	if hovered != _hover:
		_hover = hovered
		queue_redraw()
	if _length > 0.0:
		_flow.queue_redraw()
	_beacons.queue_redraw()

func _title(key: String) -> String:
	return String(_map.LANDMARK_NAMES.get(key, key))

func _text(value: String, at: Vector2, pixels: int, tint: Color, heading := false) -> void:
	var font := get_theme_font(&"font", &"JourneyHeading" if heading else &"Label")
	var baseline := roundf(font.get_ascent(pixels) - font.get_height(pixels) * 0.5)
	draw_string(font, at + Vector2(0, baseline), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)

func _draw_branches() -> void:
	for branch: Dictionary in _map.map_data.branch_paths:
		var previous := Vector2.ZERO
		for waypoint: Dictionary in branch.waypoints:
			var point: Vector2 = _projection * _map.pixel_to_world(waypoint.pos)
			if previous != Vector2.ZERO:
				_branches.draw_dashed_line(previous, point, Color("07151fc9"), 4.0, 6.0)
				_branches.draw_dashed_line(previous, point, Color("c1d8e3dc"), 1.8, 6.0)
			previous = point

func _draw() -> void:
	draw_circle(Vector2(54, 32), 10, GOLD)
	draw_circle(Vector2(49, 29), 9, INK)
	draw_polyline(PackedVector2Array([Vector2(24, 55), Vector2(40, 34), Vector2(55, 55), Vector2(63, 44), Vector2(71, 55)]), GOLD, 2.5, true)
	_text("月下华山 · 行路图", Vector2(86, 40), 27, IVORY, true)
	draw_line(Vector2(318, 24), Vector2(318, 56), RIM)
	var nearby: String = _map.nearby_landmark()
	var region: String = "幽冥" if _map.active_region == "underworld" else "华山"
	_text("所在", Vector2(343, 40), 15, MUTED)
	_text(_title(nearby) if not nearby.is_empty() else region, Vector2(390, 40), 19, CYAN)
	draw_line(Vector2(580, 24), Vector2(580, 56), RIM)
	draw_rect(Rect2(22, 82, 1012, 572), Color("796b50"), false, 1.0)
	for corner: Vector2 in [Vector2(22, 82), Vector2(1034, 82), Vector2(22, 654), Vector2(1034, 654)]:
		var inward := (Vector2(528, 368) - corner).sign()
		draw_polyline(PackedVector2Array([corner + Vector2(19 * inward.x, 0), corner, corner + Vector2(0, 19 * inward.y)]), GOLD, 2.0)
	if _length > 0.0:
		_draw_route()
	for key: String in _tags:
		_draw_tag(key)
	_draw_legend()
	var focus := _hover if not _hover.is_empty() else _target
	_text("地标" if not _hover.is_empty() else "行路", Vector2(25, 687), 16, GOLD)
	draw_line(Vector2(76, 677), Vector2(76, 697), RIM)
	_text(_detail(focus), Vector2(94, 687), 17, IVORY)

func _detail(key: String) -> String:
	var interact: String = _map.controls.prompt("interact")
	match key:
		"bow":
			return "东峰的后羿弓已取得。" if _map.has_bow else "登上东峰，在弓台按 %s 取后羿弓。" % interact
		"forge":
			if _map.has_axe:
				return "西峰近路已通。" if _map.forge_path.overview_path.visible else "已取得开山斧，可在炉庭右上方劈开斧纹试石。"
			return "在炉庭按 %s 开始营救工人、铸造开山斧。" % interact if _map.has_bow else "先到东峰取弓，再去西峰炉庭。"
		"upper_portal", "underworld_portal":
			var travel := "进入幽冥" if key == "upper_portal" else "返回华山"
			return "抵达传送门后，按 %s 或 %s %s。" % [interact, _map.controls.prompt("move_up"), travel]
		"soul":
			return "母亲的残魂已寻回。" if _map.has_soul else "沿幽冥石道向西，在魂台按 %s 寻回母亲残魂。" % interact
		"summit":
			if _map.central_split.opened:
				return "沿峰顶向左进入裂隙，乘幽冥气往返山脚。"
			if not (_map.has_bow and _map.has_axe and _map.has_soul):
				return "登顶劈山需要后羿弓、开山斧与母亲残魂。"
			var binding: String = _map.controls.prompt("axe_attack")
			return "先在操作设置中绑定「斧重击」。" if binding == "未设置" else "在山顶岩台站稳，按 %s 挥斧劈山。" % binding
		"spawn":
			return "山脚庭院是东峰、西峰和中央古道的交汇处。"
		"mother_mid":
			return "沿中央古道的折返石阶上行，通往月下山顶。"
	return "中央山体已贯通，可从峰顶或山脚进入裂隙。"

func _draw_route() -> void:
	var trace := _track.get_baked_points()
	draw_polyline(trace, Color(GOLD, 0.14), 10.0, true)
	draw_polyline(trace, Color("ffe59a"), 1.8, true)
	var count := maxi(1, roundi(_length / 102.0))
	for index in count:
		var distance := _length * (index + 0.5) / count
		var point := _track.sample_baked(distance)
		if point.distance_to(_here) < 24 or point.distance_to(_pins[_target]) < 28:
			continue
		var forward := _track.sample_baked(distance - 4).direction_to(_track.sample_baked(distance + 4))
		_arrow(point, forward, GOLD)

func _arrow(point: Vector2, forward: Vector2, tint: Color) -> void:
	var tail := point - forward * 4
	var side := forward.orthogonal() * 5.0
	var arrow := PackedVector2Array([tail - side, point + forward * 4.0, tail + side])
	draw_polyline(arrow, INK, 5.0, true)
	draw_polyline(arrow, tint, 2.6, true)

func _draw_flow() -> void:
	if _length <= 0.0:
		return
	var waves := maxi(1, ceili(_length / 164.0))
	for index in waves:
		var distance := (index + _phase) * _length / waves
		var head := _track.sample_baked(distance)
		var previous := head
		for step in range(1, 8):
			var point := _track.sample_baked(maxf(0.0, distance - step * 4.0))
			_flow.draw_line(previous, point, Color(IVORY, 1.0 - step / 8.0), 3.0, true)
			previous = point
		_flow.draw_circle(head, 7.0, Color(GOLD, 0.26))
		_flow.draw_circle(head, 3.0, Color("fff9d9"), true, -1.0, true)

func _draw_tag(key: String) -> void:
	var pin: Vector2 = _pins[key]
	var tag: Rect2 = _tags[key]
	var marker: Polygon2D = _map.overview_markers[key]
	var portal := key.ends_with("portal")
	var acquired := marker.color == JADE
	var accent := VIOLET if portal else marker.color
	var current := key == _target
	var edge := GOLD if current else accent
	var tip := pin.clamp(tag.position + Vector2(4, 4), tag.end - Vector2(4, 4))
	draw_line(pin, tip, INK, 4.0, true)
	draw_line(pin, tip, edge, 1.5, true)
	draw_circle(pin, 16.0 if current else 12.0, INK, true, -1.0, true)
	draw_arc(pin, 15.0 if current else 11.0, 0, TAU, 32, edge, 1.5, true)
	_plate.border_color = IVORY if key == _hover else edge
	_plate.bg_color = Color("234351") if key == _hover else (Color("3c2b15") if current else Color("081622f7"))
	draw_style_box(_plate, tag)
	var icon := tag.position + Vector2(16, 16)
	if portal:
		_gate(icon)
	elif acquired:
		_tick(icon)
	else:
		_landmark_icon(key, icon, accent)
	_text(_title(key), tag.position + Vector2(30, 16), 17, IVORY if not current else GOLD)

func _landmark_icon(key: String, center: Vector2, tint: Color) -> void:
	draw_set_transform(center)
	match key:
		"bow":
			draw_arc(Vector2(-4, 0), 8, -PI / 2, PI / 2, 18, tint, 1.8, true)
			draw_line(Vector2(-4, -8), Vector2(-4, 8), tint, 1.3, true)
			draw_line(Vector2(-7, 0), Vector2(8, 0), tint, 1.5, true)
		"forge":
			draw_colored_polygon(PackedVector2Array([Vector2(-8, -5), Vector2(8, -5), Vector2(3, 0), Vector2(-5, 0)]), tint)
			draw_line(Vector2.ZERO, Vector2(0, 5), tint, 4)
			draw_line(Vector2(-6, 5), Vector2(6, 5), tint, 2)
		"soul":
			draw_arc(Vector2(0, 2), 5.5, -0.6, PI + 0.6, 16, tint, 1.8, true)
			draw_polyline(PackedVector2Array([Vector2(-5, -1), Vector2(0, -8), Vector2(5, -1)]), tint, 1.8, true)
			draw_circle(Vector2(0, 2), 2, tint)
		"summit", "mother_mid":
			draw_polyline(PackedVector2Array([Vector2(-8, 6), Vector2(-1, -6), Vector2(3, 1), Vector2(5, -2), Vector2(9, 6)]), tint, 2, true)
		_:
			draw_polyline(PackedVector2Array([Vector2(-8, 0), Vector2(0, -6), Vector2(8, 0)]), tint, 2, true)
			draw_rect(Rect2(-5, 0, 10, 6), tint, false, 1.6)
	draw_set_transform(Vector2.ZERO)

func _draw_beacons() -> void:
	var pulse := 0.5 - 0.5 * cos(_phase * TAU)
	if not _target.is_empty():
		var goal: Vector2 = _pins[_target]
		_beacons.draw_circle(goal, 26 + pulse * 6, Color(GOLD, 0.14))
		_beacons.draw_arc(goal, 19 + pulse * 5, 0, TAU, 48, Color(GOLD, 1.0 - pulse * 0.62), 2.2, true)
		var tip := goal - Vector2(0, 27 + pulse * 5)
		var pointer := PackedVector2Array([tip, tip + Vector2(-10, -13), tip + Vector2(0, -10), tip + Vector2(10, -13), tip])
		_beacons.draw_polyline(pointer, INK, 4, true)
		_beacons.draw_colored_polygon(pointer.slice(0, 4), GOLD)
	_beacons.draw_circle(_here, 14, INK, true, -1.0, true)
	_beacons.draw_arc(_here, 11, 0, TAU, 36, CYAN, 2.5, true)
	_beacons.draw_arc(_here, 14 + pulse * 5, 0, TAU, 36, Color(CYAN, 0.65 * (1.0 - pulse)), 1.6, true)

func _gate(center: Vector2) -> void:
	draw_arc(center, 6, PI, TAU, 16, VIOLET, 2, true)
	for side in [-1, 1]:
		var foot := center + Vector2(side * 6, 0)
		draw_line(foot, foot + Vector2(0, 7), VIOLET, 2, true)
	draw_circle(center + Vector2(0, 2), 2, VIOLET)

func _tick(center: Vector2) -> void:
	draw_polyline(PackedVector2Array([center + Vector2(-6, 0), center + Vector2(-2, 4), center + Vector2(6, -5)]), JADE, 2.6, true)

func _diamond(center: Vector2, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([center + Vector2(0, -7), center + Vector2(7, 0), center + Vector2(0, 7), center + Vector2(-7, 0)]), tint)

func _section(title: String, top: float, height: float) -> void:
	_plate.bg_color = Color("102430")
	_plate.border_color = RIM
	draw_style_box(_plate, Rect2(1050, top, 206, height))
	_text(title, Vector2(1068, top + 26), 18, GOLD, true)
	draw_line(Vector2(1159, top + 26), Vector2(1237, top + 26), Color("796b50"))

func _draw_legend() -> void:
	_section("图例", 83, 244)
	draw_arc(Vector2(1080, 145), 9, 0, TAU, 28, CYAN, 2, true)
	draw_circle(Vector2(1080, 145), 3, CYAN)
	_diamond(Vector2(1080, 182), GOLD)
	draw_arc(Vector2(1080, 182), 10, 0, TAU, 28, GOLD, 1.5, true)
	draw_line(Vector2(1066, 219), Vector2(1094, 219), GOLD, 2.0)
	_arrow(Vector2(1082, 219), Vector2.RIGHT, GOLD)
	_gate(Vector2(1080, 256))
	draw_dashed_line(Vector2(1066, 293), Vector2(1094, 293), MUTED, 2.0, 5.0)
	var rows := ["当前位置", "当前目标", "行进方向", "两界传送门", "探索支路"]
	for index in rows.size():
		_text(rows[index], Vector2(1106, 145 + 37 * index), 17, IVORY)
	_section("行囊", 339, 168)
	var items := {"bow":"后羿弓", "forge":"开山斧", "soul":"母亲残魂"}
	var row := 403
	for key: String in items:
		var acquired: bool = _map.overview_markers[key].color == JADE
		if acquired:
			_tick(Vector2(1075, row))
		else:
			draw_arc(Vector2(1075, row), 5, 0, TAU, 20, RIM, 1.6, true)
		_text(items[key], Vector2(1093, row), 16, IVORY if acquired else MUTED)
		_text("已取得" if acquired else "未取得", Vector2(1190, row), 14, JADE if acquired else MUTED)
		row += 37
	_section("山路", 519, 134)
	var opened: bool = _map.forge_path.overview_path.visible
	draw_line(Vector2(1068, 582), Vector2(1090, 582), JADE if opened else RIM, 3)
	_text("西峰近路已通" if opened else "西峰近路未通", Vector2(1104, 582), 16, JADE if opened else MUTED)
