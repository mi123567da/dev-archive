extends Control
## Chapter-local timing display. The chapter state still owns all progression.
const OPEN := 0.35
const CLOSE := 0.65
const GOLD := Color("efbe70")
const INK := Color("08181c")
const TRACK := Rect2(24, 13, 416, 14)
var phase := 0.0
var last_strike := -1.0

func _ready() -> void:
	size = Vector2(464, 40)
	position = Vector2(640.0 - size.x * 0.5, 196)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func show_phase(value: float) -> void:
	phase = value
	queue_redraw()

func record_strike(value: float) -> bool:
	last_strike = value
	queue_redraw()
	return value >= OPEN and value <= CLOSE

func feedback() -> String:
	if last_strike < OPEN:
		return "过早，铁坯还没烧透。已有锤数保留，等白针进入金带再敲。"
	if last_strike > CLOSE:
		return "过晚，铁坯已退火。已有锤数保留，等白针绕回金带再敲。"
	return "正中火候。"

func _track_x(value: float) -> float:
	return TRACK.position.x + value * TRACK.size.x

func _draw_plate(inset: float, tint: Color) -> void:
	var right := size.x - inset
	var bottom := size.y - inset
	draw_colored_polygon(PackedVector2Array([
		Vector2(12, inset), Vector2(size.x - 12, inset),
		Vector2(right, 12), Vector2(right, size.y - 12),
		Vector2(size.x - 12, bottom), Vector2(12, bottom),
		Vector2(inset, size.y - 12), Vector2(inset, 12)
	]), tint)

func _draw_diamond(center: Vector2, radius: float, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		center + Vector2.UP * radius, center + Vector2.RIGHT * radius,
		center + Vector2.DOWN * radius, center + Vector2.LEFT * radius
	]), tint)

func _draw_track() -> void:
	_draw_plate(0.0, INK)
	_draw_plate(2.0, Color("ab7041"))
	_draw_plate(4.0, Color("103235"))
	draw_line(Vector2(12, 3), Vector2(size.x - 12, 3), GOLD, 2.0)
	draw_line(Vector2(12, 36.5), Vector2(size.x - 12, 36.5), Color("e5aa60"), 1.0)
	for edge: float in [13.0, size.x - 13.0]:
		_draw_diamond(Vector2(edge, 20), 6.0, Color("845431"))
		_draw_diamond(Vector2(edge, 20), 3.5, GOLD)

	draw_rect(TRACK.grow(2.0), INK)
	draw_rect(TRACK, Color("285053"))
	draw_line(TRACK.position, Vector2(TRACK.end.x, TRACK.position.y), Color("466d69"), 2.0)
	for tick: int in range(1, 10):
		var mark := _track_x(tick / 10.0)
		draw_line(Vector2(mark, 18), Vector2(mark, 22), Color("85aea2"), 2.0)

	var start := _track_x(OPEN)
	var band := Rect2(start, 11, _track_x(CLOSE) - start, 18)
	draw_rect(band, Color("ffeba3"))
	draw_rect(band.grow(-2.0), GOLD)
	draw_rect(Rect2(start + 2, 22, band.size.x - 4, 5), Color("de9037"))

func _draw_needle() -> void:
	var hot := phase >= OPEN and phase <= CLOSE
	var halo := Color("ff772b") if hot else Color("71ede3")
	var tip := Vector2(_track_x(phase), 10)
	var base := tip + Vector2(0, 20)
	draw_line(tip, base, Color(halo, 0.22), 22.0)
	draw_line(tip, base, Color(halo, 0.66), 13.0)
	draw_circle(base, 9.0, Color(halo, 0.35), true, -1.0, true)
	draw_line(tip, base, INK, 7.0)
	_draw_diamond(base, 7.0, INK)
	_draw_diamond(base, 5.0, halo)
	draw_line(tip, base, Color.WHITE, 3.0)
	_draw_diamond(base, 3.0, Color.WHITE)

func _draw() -> void:
	_draw_track()
	_draw_needle()
	if last_strike >= 0.0:
		var mark := _track_x(last_strike)
		draw_colored_polygon(PackedVector2Array([
			Vector2(mark - 8, 3), Vector2(mark + 8, 3), Vector2(mark, 13)
		]), INK)
		draw_colored_polygon(PackedVector2Array([
			Vector2(mark - 5, 5), Vector2(mark + 5, 5), Vector2(mark, 11)
		]), GOLD)
