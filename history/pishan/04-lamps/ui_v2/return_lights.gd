extends Control

signal finished(restored: bool)

enum Phase { ROUTING, SAILING, DOCKED, HOME, LEAVING }

const CANVAS := Vector2(1280, 720)
const EXIT_BUTTON := Rect2(1084, 32, 150, 46)
const HINT_BUTTON := Rect2(1050, 574, 184, 54)
const CONTINUE_BUTTON := Rect2(914, 573, 320, 58)
const RADIUS := 43.0
const WEST_BANK := 205.0
const EAST_BANK := 1064.0
const NORTH := 1
const EAST := 2
const SOUTH := 4
const WEST := 8
const NE := NORTH | EAST
const ES := EAST | SOUTH
const SW := SOUTH | WEST
const WN := WEST | NORTH
const NS := NORTH | SOUTH
const EW := EAST | WEST
const SIDES := [NORTH, EAST, SOUTH, WEST]
const STAGES: Array[Dictionary] = [
	{
		"title": "一渡　旧井口",
		"story": "母亲获救，华山的水还没退。循青禾留下的旧刻，送阿梁回家。",
		"rule": "转动石闸，对齐相邻的渠口，把左岸的水引到右上方的灯屋。",
		"arrival": "阿梁推开了自家的门。他把矿灯挂上檐，给后头的人认路。",
		"house": "阿梁家",
		"columns": 4, "source": 4, "goal": 3, "stops": [],
		"gates": [
			0,  0,  NE, EW,
			EW, NS, SW, 0,
			0,  0,  0,  0,
		],
	},
	{
		"title": "二渡　石门湾",
		"story": "阿梁在岸上招手。守石门的矿工还在下湾，等最后一班船。",
		"rule": "让水路经过挂金灯的石闸，接上矿工，再到右下方的灯屋。",
		"arrival": "石门湾的工友都上了岸。院里有人喊着他们的小名，挨个儿应了。",
		"house": "矿工院",
		"columns": 3, "source": 3, "goal": 8, "stops": [6],
		"gates": [
			ES, SW, 0,
			WN, NE, SW,
			WN, SW, NE,
		],
	},
	{
		"title": "三渡　双溪口",
		"story": "南北两汊还有乡亲。母亲收起伞，陪沉香再走一趟。",
		"rule": "串起两盏金灯，送乡亲们上岸，再和母亲回到右岸中间的家。",
		"house": "自家门前",
		"columns": 5, "source": 5, "goal": 9, "stops": [0, 14],
		"gates": [
			NE, ES, 0,  ES, SW,
			SW, WN, NS, ES, NE,
			NE, WN, 0,  SW, SW,
		],
	},
]

const NIGHT := Color("081e28")
const PAPER := Color("fff1d2")
const GOLD := Color("ffd187")
const MIST := Color("b3cece")
const JADE := Color("88f3dc")
const FLAME := Color("ffad4e")
const HOUSE_ROWS := [0, 2, 1]

var _phase: Phase = Phase.ROUTING
var _stage: int = 0
var _columns: int
var _source: int
var _goal: int
var _stops: Array[int] = []
var _gates: Array[int] = []
var _centers: PackedVector2Array
var _grooves: Array[PackedVector2Array] = []
var _focus: int
var _hover: Vector2 = -Vector2.ONE
var _hint_gate: int = -1
var _hint_turns: int = 0
var _best_cost: int = 0
var _entry_frame: int
var _return_key: int = 0

var _course: PackedVector2Array
var _lengths: PackedFloat64Array
var _passage: PackedFloat64Array
var _visited: int = 0
var _at_bank: bool = false
var _wet: float = 0.0
var _sailed: float = 0.0
var _elapsed: float = 0.0
var _clock: float = 0.0
var _redraw_time: float = 0.0
var _body: SystemFont = SystemFont.new()
var _heading: SystemFont = SystemFont.new()
var _halo: GradientTexture2D
var _wash: GradientTexture2D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_prepare_ink()
	_begin(0)


func _begin(number: int) -> void:
	_stage = number
	_phase = Phase.ROUTING
	_entry_frame = Engine.get_process_frames()
	var stage: Dictionary = STAGES[_stage]
	_columns = stage["columns"]
	_source = stage["source"]
	_goal = stage["goal"]
	_stops.assign(stage["stops"])
	_gates.assign(stage["gates"])
	_centers.resize(_gates.size())
	_grooves.resize(_gates.size())
	_passage.resize(_gates.size())
	for cell in range(_gates.size()):
		var column: int = cell % _columns
		var row: int = floori(float(cell) / _columns)
		var horizontal: float = lerpf(326.0, 954.0, float(column) / (_columns - 1))
		var vertical: float = _row_height(row)
		if _stage == 0 and row == 1:
			vertical += 63.0
		_centers[cell] = Vector2(horizontal, vertical)
		if _gates[cell] != 0:
			_grooves[cell] = _groove(cell)
	_focus = _source + 1 if _stage == 0 else _source
	_hint_gate = -1
	_wet = 0.0
	_sailed = 0.0
	_elapsed = 0.0
	_trace_water()
	queue_redraw()


func _row_height(row: int) -> float:
	return 211.0 + 137.0 * row


func _turn(mask: int) -> int:
	return ((mask << 1) & 15) | (mask >> 3)


func _opposite(side: int) -> int:
	return ((side << 2) & 15) | (side >> 2)


func _direction(side: int) -> Vector2:
	match side:
		NORTH: return Vector2.UP
		EAST: return Vector2.RIGHT
		SOUTH: return Vector2.DOWN
		_: return Vector2.LEFT


func _neighbor(cell: int, side: int) -> int:
	var other: int = cell
	match side:
		NORTH: other -= _columns
		SOUTH: other += _columns
		EAST:
			if cell % _columns == _columns - 1:
				return -1
			other += 1
		WEST:
			if cell % _columns == 0:
				return -1
			other -= 1
	if other < 0 or other >= _gates.size() or _gates[other] == 0:
		return -1
	return other


func _groove(cell: int) -> PackedVector2Array:
	var center: Vector2 = _centers[cell]
	var ports: PackedVector2Array = PackedVector2Array()
	for side: int in SIDES:
		if (_gates[cell] & side) != 0:
			ports.append(center + _direction(side) * RADIUS)
	if _gates[cell] == NS or _gates[cell] == EW:
		return ports
	var bend: PackedVector2Array = PackedVector2Array()
	for step in range(13):
		bend.append(ports[0].bezier_interpolate(center, center, ports[1], step / 12.0))
	return bend


func _all_stops(visited: int) -> bool:
	for stop in _stops:
		if (visited & (1 << stop)) == 0:
			return false
	return true


func _append_point(point: Vector2) -> void:
	var distance: float = 0.0
	if not _course.is_empty():
		var span: float = _course[-1].distance_to(point)
		if span < 0.01:
			return
		distance = _lengths[-1] + span
	_course.append(point)
	_lengths.append(distance)


func _trace_water() -> void:
	var previous: PackedVector2Array = _course
	_course = PackedVector2Array()
	_lengths = PackedFloat64Array()
	_passage.fill(INF)
	_visited = 0
	_at_bank = false
	var cell: int = _source
	var inlet: int = WEST
	_append_point(Vector2(WEST_BANK, _centers[cell].y))
	while cell >= 0 and (_visited & (1 << cell)) == 0:
		var entry: Vector2 = _centers[cell] + _direction(inlet) * RADIUS
		_append_point(entry)
		if (_gates[cell] & inlet) == 0:
			break
		_visited |= 1 << cell
		var slot: PackedVector2Array = _grooves[cell]
		var forward: bool = entry.is_equal_approx(slot[0])
		var before: float = _lengths[-1]
		for index in range(slot.size()):
			_append_point(slot[index] if forward else slot[-1 - index])
		_passage[cell] = (before + _lengths[-1]) * 0.5
		var outlet: int = _gates[cell] ^ inlet
		if cell == _goal and outlet == EAST:
			_at_bank = true
			_append_point(Vector2(EAST_BANK, _centers[cell].y))
			break
		cell = _neighbor(cell, outlet)
		inlet = _opposite(outlet)
	var shared: float = 0.0
	for index in range(mini(previous.size(), _course.size())):
		if not previous[index].is_equal_approx(_course[index]):
			break
		shared = _lengths[index]
	_wet = minf(_wet, shared)
	if _at_bank and _all_stops(_visited):
		_phase = Phase.SAILING
		_elapsed = 0.0


func _seek(cell: int, inlet: int, seen: int, cost: int, first: int, turns: int) -> void:
	if cell < 0 or (seen & (1 << cell)) != 0 or cost >= _best_cost:
		return
	seen |= 1 << cell
	var mask: int = _gates[cell]
	var poses: int = 2 if mask == EW or mask == NS else 4
	for step in range(poses):
		if (mask & inlet) != 0 and cost + step < _best_cost:
			var change: bool = first < 0 and step > 0
			var choice: int = cell if change else first
			var count: int = step if change else turns
			var outlet: int = mask ^ inlet
			if cell == _goal and outlet == EAST:
				if _all_stops(seen):
					_best_cost = cost + step
					_hint_gate = choice
					_hint_turns = count
			else:
				_seek(_neighbor(cell, outlet), _opposite(outlet), seen, cost + step, choice, count)
		mask = _turn(mask)


func _hint() -> void:
	_hint_gate = -1
	_best_cost = _gates.size() * 4
	_seek(_source, WEST, 0, 0, -1, 0)
	if _hint_gate >= 0:
		_focus = _hint_gate
	queue_redraw()


func _rotate_gate(cell: int) -> void:
	_focus = cell
	_gates[cell] = _turn(_gates[cell])
	_grooves[cell] = _groove(cell)
	if _hint_gate == cell and _hint_turns > 1:
		_hint_turns -= 1
	else:
		_hint_gate = -1
	_trace_water()
	queue_redraw()


func _process(delta: float) -> void:
	if _phase == Phase.LEAVING or not is_visible_in_tree():
		return
	_clock += delta
	_elapsed += delta
	var total: float = _lengths[-1]
	_wet = minf(total, _wet + delta * 820.0)
	if _phase == Phase.SAILING:
		var duration: float = total / 390.0 + 0.65
		_sailed = total * smoothstep(0.18, duration, _elapsed)
		if _elapsed >= duration:
			_phase = Phase.HOME if _stage == STAGES.size() - 1 else Phase.DOCKED
			_elapsed = 0.0
			_entry_frame = Engine.get_process_frames()
	_redraw_time += delta
	if _redraw_time >= 1.0 / 30.0:
		_redraw_time = fmod(_redraw_time, 1.0 / 30.0)
		queue_redraw()


func _scale_factor() -> float:
	return minf(size.x / CANVAS.x, size.y / CANVAS.y)


func _offset(factor: float) -> Vector2:
	return (size - CANVAS * factor) * 0.5


func _select(direction: Vector2) -> void:
	var best: float = INF
	var choice: int = _focus
	for cell in range(_gates.size()):
		if _gates[cell] == 0:
			continue
		var displacement: Vector2 = _centers[cell] - _centers[_focus]
		var ahead: float = displacement.dot(direction)
		if ahead <= 0.0:
			continue
		var score: float = ahead + 3.0 * absf(displacement.cross(direction))
		if score < best:
			best = score
			choice = cell
	if choice != _focus:
		_focus = choice
		_hint_gate = -1
		queue_redraw()


func _leave() -> void:
	if _phase == Phase.LEAVING:
		return
	var restored: bool = _phase == Phase.HOME
	_phase = Phase.LEAVING
	finished.emit(restored)


func _stop_lamp(cell: int) -> Vector2:
	return _centers[cell] + Vector2(31, -31)


func _hit_gate(cell: int, point: Vector2) -> bool:
	if point.distance_to(_centers[cell]) <= RADIUS + 10.0:
		return true
	return cell in _stops and point.distance_to(_stop_lamp(cell)) <= 18.0


func _click(point: Vector2) -> void:
	if EXIT_BUTTON.has_point(point):
		_leave()
		return
	if Engine.get_process_frames() == _entry_frame:
		return
	if _phase == Phase.ROUTING:
		if HINT_BUTTON.has_point(point):
			_hint()
			return
		for cell in range(_gates.size()):
			if _gates[cell] != 0 and _hit_gate(cell, point):
				_rotate_gate(cell)
				return
	elif CONTINUE_BUTTON.has_point(point):
		if _phase == Phase.DOCKED:
			_begin(_stage + 1)
		elif _phase == Phase.HOME:
			_leave()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()
	if _phase == Phase.LEAVING or event.is_echo():
		return
	if event is InputEventMouse:
		var factor: float = _scale_factor()
		if factor <= 0.0:
			return
		var local: InputEventMouse = make_input_local(event) as InputEventMouse
		_hover = (local.position - _offset(factor)) / factor
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_click(_hover)
		return
	var key: int = KEY_NONE
	var button: int = -1
	if event is InputEventKey:
		key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	elif event is InputEventJoypadButton:
		button = event.button_index
	else:
		return
	var confirm: bool = key == KEY_ENTER or key == KEY_KP_ENTER or key == KEY_SPACE or button == JOY_BUTTON_A
	var token: int = key if button < 0 else -1 - maxi(0, event.device)
	if not event.is_pressed():
		if confirm and _phase == Phase.HOME and _return_key != 0 and _return_key == token:
			_leave()
		return
	_hover = -Vector2.ONE
	if key == KEY_ESCAPE or button == JOY_BUTTON_B:
		_leave()
	elif confirm:
		if Engine.get_process_frames() == _entry_frame:
			return
		match _phase:
			Phase.ROUTING: _rotate_gate(_focus)
			Phase.DOCKED: _begin(_stage + 1)
			Phase.HOME: _return_key = token
	elif _phase == Phase.ROUTING:
		if key == KEY_H or button == JOY_BUTTON_Y:
			_hint()
		elif key == KEY_UP or button == JOY_BUTTON_DPAD_UP:
			_select(Vector2.UP)
		elif key == KEY_DOWN or button == JOY_BUTTON_DPAD_DOWN:
			_select(Vector2.DOWN)
		elif key == KEY_LEFT or button == JOY_BUTTON_DPAD_LEFT:
			_select(Vector2.LEFT)
		elif key == KEY_RIGHT or button == JOY_BUTTON_DPAD_RIGHT:
			_select(Vector2.RIGHT)


func _prepare_ink() -> void:
	_body.font_names = PackedStringArray([
		"Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Source Han Sans SC",
	])
	_heading.font_names = PackedStringArray([
		"STZhongsong", "Songti SC", "Noto Serif CJK SC", "Source Han Serif SC", "SimSun", "Microsoft YaHei",
	])
	_heading.font_weight = 700
	var glow: Gradient = Gradient.new()
	glow.offsets = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
	glow.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.56), Color(1, 1, 1, 0.12), Color(1, 1, 1, 0)])
	_halo = GradientTexture2D.new()
	_halo.width = 128
	_halo.height = 128
	_halo.gradient = glow
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(0.5, 0.5)
	_halo.fill_to = Vector2(1.0, 0.5)
	var sky: Gradient = Gradient.new()
	sky.offsets = PackedFloat32Array([0.0, 0.14, 0.28, 0.32, 0.57, 0.78, 1.0])
	sky.colors = PackedColorArray([
		NIGHT, Color("10303e"), Color("50828a"), Color("20515b"),
		Color("103641"), NIGHT, NIGHT,
	])
	_wash = GradientTexture2D.new()
	_wash.width = 4
	_wash.height = 720
	_wash.gradient = sky
	_wash.fill_to = Vector2.DOWN


func _shine(center: Vector2, extent: Vector2, tint: Color) -> void:
	draw_texture_rect(_halo, Rect2(center - extent, extent * 2.0), false, tint)


func _text(words: String, area: Rect2, pixels: int, tint: Color, centered: bool = false, title: bool = false) -> void:
	var font: Font = _heading if title else _body
	var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	var width: float = font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	if width > area.size.x:
		pixels = maxi(1, floori(pixels * area.size.x / width))
	var baseline: float = area.get_center().y + (font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5
	draw_string(font, Vector2(area.position.x, baseline), words, align, area.size.x, pixels, tint)


func _draw() -> void:
	var factor: float = _scale_factor()
	if factor <= 0.0 or _gates.is_empty():
		return
	var border: Vector2 = _offset(factor)
	draw_rect(Rect2(Vector2.ZERO, size), NIGHT)
	draw_set_transform(border, 0.0, Vector2.ONE * factor)
	draw_texture_rect(_wash, Rect2(Vector2.ZERO, CANVAS), false)
	_landscape()
	if _phase != Phase.HOME:
		_mine()
	_village()
	if _phase == Phase.HOME:
		_home()
	else:
		_board()
	_header()
	_footer()
	draw_set_transform(Vector2.ZERO)
	if border.y > 0.01:
		draw_rect(Rect2(0, 0, size.x, border.y), NIGHT)
		draw_rect(Rect2(0, size.y - border.y, size.x, border.y), NIGHT)
	if border.x > 0.01:
		draw_rect(Rect2(0, 0, border.x, size.y), NIGHT)
		draw_rect(Rect2(size.x - border.x, 0, border.x, size.y), NIGHT)


func _landscape() -> void:
	var moon: Vector2 = Vector2([448.0, 828.0, 640.0][_stage], 158)
	_shine(moon, Vector2(142, 104), Color("ffe7ad", 0.32))
	draw_circle(moon, 27.0, Color("ffe8ba", 0.92), true, -1.0, true)
	var distant: PackedVector2Array = PackedVector2Array([
		Vector2(0, 208), Vector2(0, 137), Vector2(87, 160), Vector2(167, 129),
		Vector2(225, 155), Vector2(263, 150), Vector2(357, 190), Vector2(437, 169),
		Vector2(465, 175), Vector2(561, 129), Vector2(636, 174), Vector2(692, 163),
		Vector2(740, 177), Vector2(846, 151), Vector2(909, 128), Vector2(967, 151),
		Vector2(993, 144), Vector2(1072, 172), Vector2(1164, 118), Vector2(1280, 142),
		Vector2(1280, 208),
	])
	draw_colored_polygon(distant, Color("2a5361"))
	for cloud in range(6):
		var drift: float = 32.0 * sin(_clock * 0.09 + cloud * 1.8)
		var center: Vector2 = Vector2(80.0 + cloud * 223.0 + drift, 174.0 + (cloud % 3) * 11.0)
		_shine(center, Vector2(244, 21), Color("c0e7dd", 0.28))
		_shine(center + Vector2(66, 5), Vector2(128, 6), Color("d2f1e6", 0.18))
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, 219), Vector2(0, 128), Vector2(103, 157), Vector2(163, 146),
		Vector2(175, 168), Vector2(238, 177), Vector2(294, 199), Vector2(421, 211),
		Vector2(550, 184), Vector2(632, 202), Vector2(702, 194), Vector2(805, 213),
		Vector2(966, 189), Vector2(1010, 157), Vector2(1066, 177), Vector2(1148, 148),
		Vector2(1280, 126), Vector2(1280, 219),
	]), Color("173f4a"))
	_shine(Vector2(630, 220), Vector2(690, 20), Color("95cdbf", 0.28))
	_reflection(Vector2(moon.x, 222), 116.0, 0.27)
	for streak in range(80):
		var depth: float = float((streak * 113) % 321)
		var sway: float = sin(_clock * 0.62 + streak * 2.3)
		var point: Vector2 = Vector2((streak * 379) % 1262 + sway * 11.0, 224 + depth)
		var length: float = 9.0 + float((streak * 37) % 72) + sway * 5.0
		draw_line(point, point + Vector2(length, 0), Color("93d1cb", 0.105 + sway * 0.045), 1.25)
	for cloud in range(3):
		var fog: Vector2 = Vector2(250 + 400 * cloud + 58.0 * sin(_clock * 0.08 + cloud), 285 + cloud * 112)
		_shine(fog, Vector2(320, 25), Color("9ed6d1", 0.09))


func _reflection(base: Vector2, depth: float, strength: float) -> void:
	_shine(base + Vector2(0, depth * 0.36), Vector2(34, depth * 0.78), Color(FLAME, 0.21 * strength))
	for ripple in range(10):
		var amount: float = ripple / 10.0
		var wave: float = sin(1.65 * _clock + ripple * 4.1 + base.x)
		var middle: Vector2 = base + Vector2(wave * (3.0 + amount * 8.0), amount * depth)
		var span: Vector2 = Vector2(8.5 + wave * 4.8 + amount * 5.0, 0)
		draw_line(middle - span, middle + span, Color(GOLD, strength * (1.0 - amount) * 0.7), 2.2)


func _lamp(center: Vector2, scale_by: float, glowing: bool) -> void:
	var radius: float = 7.0 * scale_by
	if glowing:
		var flicker: float = 0.65 + 0.08 * sin(3.0 * _clock + center.x)
		_shine(center, Vector2(5.6, 6.5) * radius, Color(FLAME, flicker))
	draw_line(center + Vector2(0, radius), center + Vector2(0, 1.9 * radius), Color("b47743"), 2.0)
	draw_rect(Rect2(center - Vector2(0.82, 1.22) * radius, Vector2(1.64, 2.44) * radius), Color("624731"))
	draw_circle(center, radius, Color("ffb044") if glowing else Color("576462"), true, -1.0, true)
	draw_rect(Rect2(center - Vector2(0.48, 0.95) * radius, Vector2(0.96, 1.9) * radius), PAPER if glowing else Color("85938a"))


func _mine() -> void:
	var height: float = _centers[_source].y
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, 110), Vector2(63, 127), Vector2(87, 165), Vector2(118, 176),
		Vector2(140, 236), Vector2(133, height - 112), Vector2(163, height - 91),
		Vector2(172, height - 38), Vector2(151, height + 10), Vector2(119, height + 16),
		Vector2(102, height + 43), Vector2(51, height + 49), Vector2(0, height + 81),
	]), Color("0a232c"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(64, 132), Vector2(88, 165), Vector2(118, 176), Vector2(140, 236),
		Vector2(133, height - 112), Vector2(163, height - 91), Vector2(170, height - 48),
		Vector2(119, height - 89), Vector2(107, 216), Vector2(83, 202),
	]), Color("24505a"))
	for seam in range(4):
		var top: Vector2 = Vector2(8 + seam * 22, 151 + seam * 19)
		draw_polyline(PackedVector2Array([
			top, top + Vector2(7, 29), top + Vector2(22, 42), top + Vector2(20, 73),
		]), Color("1b3e47"), 2.0, true)
	var mouth: Vector2 = Vector2(80, height - 52)
	draw_circle(mouth, 43.0, Color("06151d"), true, -1.0, true)
	draw_rect(Rect2(mouth - Vector2(43, 0), Vector2(86, 55)), Color("06151d"))
	for post: int in [-1, 1]:
		var foot: Vector2 = Vector2(80 + post * 44, height)
		draw_line(foot, foot + Vector2(-post * 7, -83), Color("574639"), 9.0)
		draw_line(foot + Vector2(0, -48), foot + Vector2(-post * 28, -78), Color("745739"), 5.0)
	draw_line(mouth - Vector2(55, 29), mouth + Vector2(56, -29), Color("7a6244"), 9.0)
	draw_line(mouth - Vector2(55, 34), mouth + Vector2(56, -34), Color("bd9461"), 2.0)
	draw_line(mouth, mouth - Vector2(0, 29), Color("a08151"), 1.8)
	_lamp(mouth, 1.24, true)
	_lamp(Vector2(112, 207), 0.7, true)
	for post in range(4):
		var pier: Vector2 = Vector2(55 + post * 39, height)
		draw_line(pier - Vector2(0, 10), pier + Vector2(0, 24 - post * 3), Color("0a171c"), 7.0)
	draw_rect(Rect2(19, height - 5, 184, 10), Color("46372f"))
	draw_line(Vector2(19, height - 6), Vector2(199, height - 6), Color("bf9364"), 2.0)
	_reflection(Vector2(151, height + 17), 102.0, 0.65)
	_reflection(Vector2(83, height + 53), 84.0, 0.36)
	if _phase == Phase.ROUTING:
		for person in range(2):
			var head: Vector2 = Vector2(125 + person * 18, height - 34 + person * 3)
			draw_line(head + Vector2(0, 6), head + Vector2(-2, 27), Color("061a22"), 12.0)
			draw_circle(head, 6.0, Color("05171d"), true, -1.0, true)
			draw_arc(head, 6.4, PI + 0.3, TAU, 10, GOLD, 1.8, true)


func _village() -> void:
	draw_colored_polygon(PackedVector2Array([
		Vector2(1280, 108), Vector2(1224, 125), Vector2(1193, 177), Vector2(1116, 192),
		Vector2(1081, 228), Vector2(1160, 270), Vector2(1146, 307), Vector2(1096, 343),
		Vector2(1110, 390), Vector2(1185, 425), Vector2(1119, 469), Vector2(1082, 520),
		Vector2(1209, 549), Vector2(1280, 549),
	]), Color("102c33"))
	for index in range(STAGES.size()):
		var ground: float = _row_height(HOUSE_ROWS[index])
		var lit: bool = index < _stage or (index == _stage and _phase in [Phase.DOCKED, Phase.HOME])
		var current: bool = index == _stage and not lit
		var center: Vector2 = Vector2(1165 + (index % 2) * 14, ground)
		if lit:
			_reflection(Vector2(1083, ground + 12), 67.0, 0.92)
			_shine(center + Vector2(0, -32), Vector2(125, 95), Color(FLAME, 0.45))
		draw_colored_polygon(PackedVector2Array([
			Vector2(EAST_BANK - 5, ground), Vector2(1094, ground - 7), Vector2(1280, ground - 7),
			Vector2(1280, ground + 36), Vector2(1177, ground + 41),
			Vector2(1112, ground + 30), Vector2(1099, ground + 10),
		]), Color("091e26"))
		draw_line(Vector2(EAST_BANK, ground), Vector2(1269, ground), Color("9c835d") if lit else Color("4a6566"), 5.0)
		_house(center, lit)
		if current:
			var dock: Vector2 = Vector2(EAST_BANK, ground)
			_shine(dock, Vector2(43, 43), Color(GOLD, 0.42))
			draw_arc(dock, 17.0 + 2.0 * sin(_clock * 3.0), 0, TAU, 32, GOLD, 2.0, true)
		var label_color: Color = GOLD if lit or current else Color("91acac")
		var name_text: String = STAGES[index]["house"]
		_text(name_text, Rect2(center.x - 61, ground + 4, 122, 26), 17, label_color, true)


func _house(base: Vector2, lit: bool) -> void:
	draw_rect(Rect2(base - Vector2(55, 54), Vector2(110, 54)), Color("422f27") if lit else Color("172a30"))
	var pane: Color = Color("ffcb74") if lit else Color("34505a")
	for side: int in [-1, 1]:
		var window: Vector2 = base + Vector2(33 * side, -26)
		if lit:
			_shine(window, Vector2(50, 42), Color("ff9028", 0.6))
		draw_rect(Rect2(window - Vector2(13, 13), Vector2(26, 26)), pane)
		draw_line(window - Vector2(13, 2), window + Vector2(13, -2), Color("382a24"), 2.0)
		draw_line(window - Vector2(0, 13), window + Vector2(0, 13), Color("382a24"), 2.0)
	draw_rect(Rect2(base - Vector2(11, 38), Vector2(22, 38)), Color("a36034") if lit else Color("0a1b25"))
	draw_line(base - Vector2(0, 38), base, Color("251f20"), 2.0)
	var eaves: PackedVector2Array = PackedVector2Array([
		base + Vector2(-80, -63), base + Vector2(-64, -60), base + Vector2(-44, -65),
		base + Vector2(-15, -80), base + Vector2(0, -92), base + Vector2(16, -80),
		base + Vector2(44, -65), base + Vector2(67, -60), base + Vector2(80, -64),
	])
	var roof: PackedVector2Array = eaves.duplicate()
	roof.append(base + Vector2(58, -48))
	roof.append(base + Vector2(-57, -48))
	draw_colored_polygon(roof, Color("071d28"))
	draw_polyline(eaves, Color("71938e"), 2.3, true)
	draw_line(base + Vector2(-58, -48), base + Vector2(58, -48), Color("b07a45") if lit else Color("496573"), 3.0)
	_lamp(base + Vector2(-62, -36), 0.94, lit)


func _board() -> void:
	_canal(_course[0], _centers[_source])
	_canal(_centers[_goal], Vector2(EAST_BANK, _centers[_goal].y))
	for cell in range(_gates.size()):
		if _gates[cell] == 0:
			continue
		for side: int in [EAST, SOUTH]:
			var other: int = _neighbor(cell, side)
			if other >= 0:
				_canal(_centers[cell], _centers[other])
	for cell in range(_gates.size()):
		if _gates[cell] != 0:
			_stone(cell)
	_water()
	for stop in _stops:
		var lamp: Vector2 = _stop_lamp(stop)
		if _sailed >= _passage[stop]:
			_shine(lamp, Vector2(23, 23), Color(GOLD, 0.75))
			draw_circle(lamp, 4, PAPER, true, -1.0, true)
		else:
			var reached: bool = _wet >= _passage[stop]
			var pulse: float = 2.2 * sin(3.2 * _clock) if not reached else 0.0
			draw_circle(lamp, 15, NIGHT, true, -1.0, true)
			draw_arc(lamp, 15.0 + pulse, 0, TAU, 24, JADE if reached else GOLD, 2.0, true)
			_lamp(lamp, 1.07, true)
	_boat(_point_at(_sailed))


func _canal(start: Vector2, end: Vector2) -> void:
	draw_line(start, end, Color("071b25"), 28.0, true)
	draw_line(start, end, Color("496367"), 22.0, true)
	draw_line(start, end, Color("0a2631"), 17.0, true)
	draw_line(start, end, Color("24505a"), 9.0, true)


func _stone(cell: int) -> void:
	var center: Vector2 = _centers[cell]
	var selected: bool = _phase == Phase.ROUTING and cell == _focus
	var hover: bool = _phase == Phase.ROUTING and _hit_gate(cell, _hover)
	var filled: bool = _passage[cell] <= _wet
	draw_circle(center + Vector2(0, 4), RADIUS + 4.0, Color("051a23"), true, -1.0, true)
	draw_circle(center, RADIUS + 2.0, Color("5e8686") if filled else Color("485f65"), true, -1.0, true)
	draw_circle(center, RADIUS - 1.0, Color("254853") if filled else Color("223943"), true, -1.0, true)
	draw_arc(center, RADIUS - 6.0, 0, TAU, 48, Color("698687"), 1.3, true)
	for side: int in SIDES:
		var axis: Vector2 = _direction(side)
		if (_gates[cell] & side) == 0:
			draw_line(center + axis * 32.0, center + axis * 40.0, Color("859794"), 2.0, true)
	var groove: PackedVector2Array = _grooves[cell]
	draw_polyline(groove, Color("081b24"), 26.0, true)
	draw_polyline(groove, Color("a3bbb4"), 18.0, true)
	draw_polyline(groove, Color("42616a"), 12.0, true)
	if selected or hover:
		var focus_color: Color = GOLD if cell == _hint_gate else PAPER
		if selected:
			var radius: float = RADIUS + 9.0 + sin(_clock * 3.0) * 1.3
			for corner in range(4):
				var angle: float = PI * 0.25 + corner * PI * 0.5
				draw_arc(center, radius, angle - 0.44, angle + 0.44, 16, focus_color, 4.0, true)
			draw_arc(center, RADIUS + 4.0, 0, TAU, 48, Color(focus_color, 0.52), 1.5, true)
		else:
			draw_arc(center, RADIUS + 5.0, 0, TAU, 48, MIST, 2.0, true)


func _point_at(distance: float) -> Vector2:
	var index: int = clampi(_lengths.bsearch(distance), 1, _course.size() - 1)
	return _course[index - 1].move_toward(_course[index], distance - _lengths[index - 1])


func _ribbon(distance: float) -> PackedVector2Array:
	var end: int = _lengths.bsearch(distance)
	var strip: PackedVector2Array = _course.slice(0, end)
	strip.append(_point_at(distance))
	return strip


func _water() -> void:
	if _wet < 0.1:
		return
	var stream: PackedVector2Array = _ribbon(_wet)
	draw_polyline(stream, Color("14877e"), 16.0, true)
	draw_polyline(stream, Color("45ccb7"), 9.0, true)
	draw_polyline(stream, Color("a2f8dc"), 2.4, true)
	if _sailed > 0.1:
		var wake: PackedVector2Array = _ribbon(_sailed)
		draw_polyline(wake, Color("ce8135"), 9.0, true)
		draw_polyline(wake, GOLD, 5.0, true)
	var travel: float = fmod(_clock * 76.0, 58.0)
	while travel < _wet:
		var droplet: Vector2 = _point_at(travel)
		var shine: Color = GOLD if travel < _sailed else JADE
		_shine(droplet, Vector2(14, 14), Color(shine, 0.6))
		draw_circle(droplet, 2.5, Color("f4fff2"), true, -1.0, true)
		travel += 58.0
	if _phase == Phase.ROUTING:
		var tip: Vector2 = stream[-1]
		_shine(tip, Vector2(22, 22), Color(JADE, 0.8))
		if not _at_bank and _wet >= _lengths[-1]:
			draw_arc(tip, 9.5 + 1.5 * sin(_clock * 4.0), 0, TAU, 22, PAPER, 2.3, true)
		draw_circle(tip, 4.0, PAPER, true, -1.0, true)


func _boat(position_on_water: Vector2) -> void:
	var hull: Vector2 = position_on_water + Vector2(0, 1.6 * sin(2.6 * _clock))
	_shine(hull, Vector2(53, 25), Color(FLAME, 0.46))
	draw_line(hull + Vector2(-24, 8), hull + Vector2(24, 8), Color("0a1b23"), 4.0, true)
	draw_line(hull + Vector2(-15, 13), hull + Vector2(9, 13), Color(GOLD, 0.65), 1.5, true)
	draw_line(hull + Vector2(-14, -6), hull + Vector2(-30, 8), Color("d9ab72"), 2.3, true)
	draw_circle(hull + Vector2(-10, -17), 4.6, Color("081a20"), true, -1.0, true)
	draw_line(hull + Vector2(-10, -14), hull + Vector2(-14, -3), Color("4e3527"), 7.0, true)
	draw_line(hull + Vector2(10, -30), hull + Vector2(10, -4), Color("4a3025"), 2.6, true)
	_lamp(hull + Vector2(9, -21), 1.05, true)
	draw_colored_polygon(PackedVector2Array([
		hull + Vector2(-32, -11), hull + Vector2(-18, -5), hull + Vector2(16, -5),
		hull + Vector2(33, -13), hull + Vector2(22, 4), hull + Vector2(-19, 4),
	]), Color("392321"))
	draw_polyline(PackedVector2Array([
		hull + Vector2(-32, -11), hull + Vector2(-18, -5), hull + Vector2(16, -5), hull + Vector2(33, -13),
	]), GOLD, 2.7, true)


func _button(area: Rect2, label: String, primary: bool = false) -> void:
	var hover: bool = area.has_point(_hover)
	var fill: Color = Color("27464a") if hover else Color("112f39")
	var rim: Color = JADE if hover else Color("618487")
	if primary:
		fill = Color("ffe2a2") if hover else GOLD
		rim = PAPER
	draw_rect(area, fill)
	draw_rect(area, rim, false, 1.5)
	if primary:
		draw_rect(area.grow(-5.0), Color("965b30"), false, 1.0)
	_text(label, area.grow(-8.0), 21 if primary else 18, NIGHT if primary else PAPER, true, primary)


func _header() -> void:
	var home: bool = _phase == Phase.HOME
	var title: String = "归灯　人间" if home else STAGES[_stage]["title"]
	var story: String = "山水慢慢退了。青禾的旧刻旁，系着最后一只归舟。" if home else STAGES[_stage]["story"]
	var lit: int = _stage + (1 if _phase in [Phase.DOCKED, Phase.HOME] else 0)
	_text("灯引归舟", Rect2(43, 20, 190, 68), 44, PAPER, false, true)
	draw_rect(Rect2(240, 32, 27, 47), Color("a64432"))
	draw_rect(Rect2(243, 35, 21, 41), Color("f4b186"), false, 1.0)
	_text("归", Rect2(243, 36, 21, 19), 15, PAPER, true, true)
	_text("灯", Rect2(243, 55, 21, 19), 15, PAPER, true, true)
	draw_line(Vector2(290, 27), Vector2(290, 82), Color("55777a"), 1.0)
	_text(title, Rect2(315, 15, 290, 38), 26, GOLD, false, true)
	_text(story, Rect2(315, 56, 738, 37), 19, Color("d4e3db"))
	_text("灯屋已亮  %d / 3" % lit, Rect2(870, 18, 185, 32), 17, MIST, true)
	_button(EXIT_BUTTON, "返程  Esc / B" if home else "离开  Esc / B")
	draw_line(Vector2(43, 107), Vector2(1234, 107), Color("b3c5b1", 0.32), 1.0)


func _status() -> String:
	if _hint_gate >= 0:
		var mask: int = _gates[_hint_gate]
		for step in range(_hint_turns):
			mask = _turn(mask)
		var names: Dictionary = {NE: "上、右", ES: "右、下", SW: "下、左", WN: "左、上", NS: "上、下", EW: "左、右"}
		return "青禾旧刻　选中的石闸再转 %d 次，渠口朝%s。" % [_hint_turns, names[mask]]
	if _at_bank:
		return "水能到岸，金灯旁还有人在等。把岔口转向他们，船才会走。"
	if _stops.is_empty():
		return "水珠停在断口。白圈是选中的闸，每次顺时针转九十度，转一圈就复原。"
	var count: int = 0
	for stop in _stops:
		if (_visited & (1 << stop)) != 0:
			count += 1
	return "已串起金灯  %d / %d　　水珠停在断口。两边渠口相对，水才能往前流。" % [count, _stops.size()]


func _footer() -> void:
	draw_rect(Rect2(0, 550, 1280, 170), NIGHT)
	draw_line(Vector2(44, 550), Vector2(1235, 550), Color("78938a"), 1.5)
	draw_line(Vector2(44, 653), Vector2(1235, 653), Color("29464e"), 1.0)
	var headline: String
	var detail: String
	var stage: Dictionary = STAGES[_stage]
	var detail_color: Color = MIST
	match _phase:
		Phase.ROUTING:
			headline = stage["rule"]
			detail = _status()
			if _hint_gate >= 0 or _at_bank:
				detail_color = GOLD
			_button(HINT_BUTTON, "看提示　H / Y")
			_text("鼠标单击石闸", Rect2(44, 660, 178, 49), 18, PAPER)
			_text("方向键 / 十字键　选闸", Rect2(239, 660, 234, 49), 18, MIST)
			_text("空格 / Enter / A　转动", Rect2(511, 660, 256, 49), 18, MIST)
			_text("H / Y　提示", Rect2(825, 660, 152, 49), 18, MIST)
			_text("Esc / B　离开", Rect2(1075, 660, 159, 49), 18, MIST)
		Phase.SAILING:
			headline = "水路已通　·　归舟正驶向%s" % stage["house"]
			var boarded: int = 0
			for stop in _stops:
				if _sailed >= _passage[stop]:
					boarded += 1
			detail = "阿梁扶住船头的矿灯。远处，有人推开了一扇窗。"
			if not _stops.is_empty():
				detail = "已接到  %d / %d  处等船的人" % [boarded, _stops.size()]
			draw_line(Vector2(44, 550), Vector2(44 + 1191 * _sailed / _lengths[-1], 550), GOLD, 3.0)
			_text("靠岸后灯屋会亮起。此时按 Esc / B 可离开。", Rect2(44, 661, 970, 48), 18, MIST)
		Phase.DOCKED:
			headline = "%s　灯亮了" % stage["house"]
			detail = stage["arrival"]
			_button(CONTINUE_BUTTON, "去下一渡　 Enter / A", true)
			_text("单击按钮或按空格、Enter、手柄 A 继续　　Esc / B 离开", Rect2(44, 661, 966, 48), 18, MIST)
		Phase.HOME:
			headline = "三渡已毕　·　万家灯火"
			detail = "阿梁、矿工和乡亲们都已平安上岸。沉香也和母亲回了家。"
			_button(CONTINUE_BUTTON, "返回探索　 Enter / A", true)
			var instruction: String = "单击返程，或按 Enter / A、Esc / B 返回华山。"
			if _return_key != 0:
				instruction = "松开确认键，返回华山。"
			_text(instruction, Rect2(44, 661, 966, 48), 18, MIST)
		_: return
	_text(headline, Rect2(44, 563, 850, 41), 23, PAPER, false, true)
	_text(detail, Rect2(44, 607, 850, 32), 18, detail_color)


func _home() -> void:
	_shine(Vector2(807, 353), Vector2(462, 262), Color(NIGHT, 0.9))
	var frame: Rect2 = Rect2(62, 145, 531, 370)
	draw_rect(frame.grow(11), Color("071b21"))
	draw_rect(frame, Color("613723"))
	draw_rect(frame, Color("a27142"), false, 3.0)
	var warmth: float = 0.88 + sin(_clock * 2.6) * 0.045
	_shine(Vector2(324, 351), Vector2(337, 280), Color("ff9f3f", warmth))
	_shine(Vector2(321, 355), Vector2(189, 164), Color("ffe394", warmth))
	var wood: Color = Color("301e20")
	for pillar: int in [80, 125, 529, 575]:
		draw_line(Vector2(pillar, 149), Vector2(pillar, 510), wood, 10.0)
	for beam: int in [169, 200, 486]:
		draw_line(Vector2(65, beam), Vector2(590, beam), wood, 9.0)
	for panel in range(10):
		var stud: float = 125.0 + 40.4 * panel
		draw_line(Vector2(stud, 169), Vector2(stud, 200), wood, 5.0)
	for crossbar: int in [241, 350, 460]:
		draw_line(Vector2(80, crossbar), Vector2(125, crossbar), wood, 6.0)
		draw_line(Vector2(529, crossbar), Vector2(575, crossbar), wood, 6.0)
	_silhouette(Vector2(192, 319), 1.0, false)
	_silhouette(Vector2(461, 295), -1.0, true)
	draw_rect(Rect2(205, 420, 239, 15), wood)
	draw_rect(Rect2(219, 432, 15, 54), wood)
	draw_rect(Rect2(415, 432, 15, 54), wood)
	draw_line(Vector2(205, 420), Vector2(444, 420), GOLD, 2.0)
	_supper(Vector2(259, 420), 1.0)
	_supper(Vector2(390, 420), -1.0)
	var flame: Vector2 = Vector2(325, 363)
	draw_line(Vector2(325, 418), Vector2(325, 381), wood, 6.0)
	draw_line(Vector2(307, 417), Vector2(343, 417), wood, 5.0)
	draw_arc(Vector2(325, 368), 18.0, 0.34, PI - 0.34, 20, wood, 6.0, true)
	_shine(flame, Vector2(85, 93), Color("ffcb51", warmth))
	draw_colored_polygon(PackedVector2Array([
		flame + Vector2(-7, 7), flame + Vector2(-5, -4), flame + Vector2(sin(_clock * 4.0) * 2.5, -18),
		flame + Vector2(6, -2), flame + Vector2(7, 7), flame + Vector2(0, 12),
	]), Color("fffbe2"))
	draw_rect(Rect2(61, 489, 533, 27), wood)
	draw_line(Vector2(59, 489), Vector2(597, 489), Color("b37840"), 3.0)
	_text("母  亲", Rect2(631, 230, 350, 46), 22, GOLD, false, true)
	draw_line(Vector2(635, 288), Vector2(705, 288), Color("b79b6b"), 1.5)
	_text("“沉香，把灯往里挪挪。", Rect2(617, 308, 402, 51), 29, PAPER, false, true)
	_text("今夜，照得见两双筷子了。”", Rect2(632, 362, 404, 51), 29, PAPER, false, true)


func _silhouette(head: Vector2, facing: float, mother: bool) -> void:
	var ink: Color = Color("291e22")
	var crown: Vector2 = head + Vector2(-12.0 * facing, -33)
	draw_circle(crown, 18.0 if mother else 11.0, ink, true, -1.0, true)
	draw_circle(head, 32.0, ink, true, -1.0, true)
	draw_colored_polygon(PackedVector2Array([
		head + Vector2(22 * facing, -8), head + Vector2(37 * facing, 10),
		head + Vector2(30 * facing, 13), head + Vector2(26 * facing, 29),
		head + Vector2(9 * facing, 33), head + Vector2(11 * facing, 46),
		head + Vector2(27 * facing, 56), head + Vector2(55 * facing, 99),
		Vector2(head.x + 34 * facing, 485), Vector2(head.x - 61 * facing, 485),
		head + Vector2(-46 * facing, 66), head + Vector2(-22 * facing, 30),
		head + Vector2(-27 * facing, 9),
	]), ink)
	if mother:
		draw_line(crown + Vector2(-14, 4), crown + Vector2(28, -8), Color("995936"), 3.5, true)
		draw_circle(crown + Vector2(29, -8), 4.0, GOLD, true, -1.0, true)
	else:
		draw_line(crown + Vector2(-12, 5), crown + Vector2(10, 6), Color("b95534"), 4.0, true)
	draw_polyline(PackedVector2Array([
		head + Vector2(27 * facing, -14), head + Vector2(36 * facing, 10),
		head + Vector2(30 * facing, 13), head + Vector2(26 * facing, 29),
		head + Vector2(9 * facing, 33),
	]), Color("feb269"), 2.3, true)
	draw_line(head + Vector2(3 * facing, 47), head + Vector2(32 * facing, 86), Color("73432f"), 3.0, true)


func _supper(base: Vector2, facing: float) -> void:
	for stick in range(2):
		draw_line(base + Vector2(stick * 4 * facing, -13), base + Vector2((-23 + stick * 6) * facing, -53), Color("522e20"), 2.3, true)
	draw_colored_polygon(PackedVector2Array([
		base + Vector2(-24, -20), base + Vector2(24, -20), base + Vector2(18, -8),
		base + Vector2(9, -1), base + Vector2(-9, -1), base + Vector2(-18, -8),
	]), Color("4c2f27"))
	draw_line(base + Vector2(-24, -20), base + Vector2(24, -20), Color("ffe5a7"), 2.0)
	for wisp in range(2):
		var steam: PackedVector2Array = PackedVector2Array()
		for step in range(10):
			var curl: float = sin(_clock * 1.8 - step * 0.63 + base.x + wisp) * 3.5
			steam.append(base + Vector2(curl + (wisp * 11 - 2) * facing, -26.0 - step * 4.5))
		draw_polyline(steam, Color(PAPER, 0.48 - wisp * 0.16), 1.8, true)
