extends Control
## Chapter-local timing display. The chapter state still owns all progression.
const OPEN := 0.35
const CLOSE := 0.65
const GOLD := Color("efbe70")
var phase := 0.0
var last_strike := -1.0

func _ready() -> void:
	position = Vector2(432, 500)
	size = Vector2(416, 38)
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

func _draw() -> void:
	var w := size.x
	draw_rect(Rect2(-4, -4, w + 8, 42), Color("14232a"))
	draw_rect(Rect2(0, 12, w, 12), Color("51636a"))
	draw_rect(Rect2(OPEN * w, 9, (CLOSE - OPEN) * w, 18), GOLD)
	# A notch above the track stays at the previous impact while the needle moves.
	if last_strike >= 0:
		var x := last_strike * w
		draw_colored_polygon(PackedVector2Array([Vector2(x - 5, 0), Vector2(x + 5, 0), Vector2(x, 8)]), GOLD)
	var needle := Vector2(phase * w, 7)
	draw_line(needle, needle + Vector2(0, 24), Color("17252c"), 7)
	draw_line(needle, needle + Vector2(0, 24), Color.WHITE, 3)
