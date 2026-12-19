extends RefCounted

const INK := Color("14262b")
const JADE := Color("285050")
const BRONZE := Color("bc8840")
const GOLD := Color("ffcb59")
const LIGHT := Color("fff2b3")

var _font := SystemFont.new()

func _init() -> void:
	_font.font_names = PackedStringArray(["STZhongsong", "Songti SC", "Noto Serif CJK SC", "Microsoft YaHei", "SimSun"])
	_font.font_weight = 700

# A single bright tip is readable against the moon, the other sparks mark the grade.
func flow(canvas: Node2D, point: Vector2, direction: Vector2, fade: float, clock:=0.0, strength:=1.0) -> void:
	if fade<0.01: return
	var wave:=sin(clock*TAU+point.x*0.016)
	var normal := Vector2(direction.y, -direction.x)*signf(direction.x)
	var lift:=10.0+(2.2*wave+1.0)*strength
	var size:=0.62+strength*0.46
	canvas.draw_set_transform(point+normal*lift,direction.angle(),Vector2.ONE*size)
	var wing:=2.9+sin(clock*TAU*3.0)*1.1
	var tail:=PackedVector2Array([Vector2(-21,1.5),Vector2(-12,1.6*wave),Vector2(-2,0)])
	canvas.draw_polyline(tail,Color("aa6e32",fade*.56),2.7,true)
	canvas.draw_polyline(tail,Color("ffe297",fade*.83),1.2,true)
	for i in 3:
		var r:float=14.0-i*3.6
		canvas.draw_circle(Vector2.ZERO,r,Color(1.0,.71,.21,fade*(0.068+i*.044)),true,-1,true)
	var winglet:=PackedVector2Array([Vector2(-6,-wing),Vector2(6,0),Vector2(-6,wing),Vector2(-2,0)])
	canvas.draw_colored_polygon(winglet,Color("fff8c4",fade))
	canvas.draw_polyline(PackedVector2Array([winglet[0],winglet[1],winglet[2]]),Color("976428",fade*.65),1.3,true)
	canvas.draw_circle(Vector2(2.6,0),2.1,Color("fffdf3",fade),true,-1,true)
	canvas.draw_circle(Vector2(-16,-3.4*wave),1.6,Color("ffe797",fade*.82),true,-1,true)
	canvas.draw_set_transform(Vector2.ZERO,0.0)

func landing(canvas: Node2D, point: Vector2, fade: float) -> void:
	var seal := PackedVector2Array([Vector2(-18, -2), Vector2(0, -8), Vector2(18, -2), Vector2(0, 4), Vector2(-18, -2)])
	canvas.draw_set_transform(point, 0.0)
	canvas.draw_polyline(seal, Color(INK, fade), 5.0, true)
	canvas.draw_polyline(seal, Color(GOLD, fade), 2.4, true)
	canvas.draw_line(Vector2(-6, -2), Vector2(6, -2), Color(LIGHT, fade), 2.5, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)

func descent(canvas: Node2D, feet: Vector2, point: Vector2, pulse: float) -> void:
	var depth := point.y - feet.y
	if depth > 66.0:
		signpost(canvas, point, "下穿", Vector2.DOWN, 1.0, pulse)
	else:
		landing(canvas, point, 1.0)
	drop_chevrons(canvas,feet,pulse)

func drop_chevrons(canvas: Node2D, feet: Vector2, pulse: float) -> void:
	var chevron := PackedVector2Array([Vector2(-10, 0), Vector2(0, 6), Vector2(10, 0)])
	for index in range(2):
		canvas.draw_set_transform(feet + Vector2(0, 6 + index * 9 + pulse * 3.0), 0.0)
		canvas.draw_polyline(chevron, INK, 5.5, true)
		canvas.draw_polyline(chevron, GOLD.lerp(LIGHT, pulse), 2.8, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)

func signpost(canvas: Node2D, point: Vector2, title: String, direction: Vector2, fade: float, pulse: float) -> void:
	var slab := PackedVector2Array([
		Vector2(-32, -4), Vector2(-32, -29), Vector2(-24, -35), Vector2(-9, -35),
		Vector2(0, -40), Vector2(9, -35), Vector2(24, -35), Vector2(32, -29),
		Vector2(32, -4), Vector2(-32, -4),
	])
	canvas.draw_set_transform(point, 0.0)
	canvas.draw_colored_polygon(slab.slice(0, slab.size() - 1), Color(INK, fade))
	canvas.draw_polyline(slab, Color(INK, fade), 4.5, true)
	canvas.draw_polyline(slab, Color(BRONZE, fade), 1.8, true)
	canvas.draw_rect(Rect2(-29, -29, 58, 20), Color(JADE, fade * 0.72))
	canvas.draw_line(Vector2(-35, -3), Vector2(35, -3), Color(INK, fade), 7.0, true)
	canvas.draw_line(Vector2(-34, -5), Vector2(34, -5), Color(GOLD, fade), 1.6, true)
	canvas.draw_string(_font, Vector2(-28, -14), title, HORIZONTAL_ALIGNMENT_CENTER, 34.0, 15, Color(LIGHT, fade))
	var crest := PackedVector2Array([Vector2(-9, -34), Vector2(0, -39), Vector2(9, -34)])
	canvas.draw_polyline(crest, Color(GOLD, fade), 2.0, true)
	var glint := Color(GOLD.lerp(LIGHT, pulse), fade)
	if direction.is_zero_approx():
		canvas.draw_rect(Rect2(10, -27, 15, 15), Color(Color("a14532"), fade))
		var mountain := PackedVector2Array([Vector2(13, -21), Vector2(13, -16), Vector2(22, -16), Vector2(22, -21)])
		canvas.draw_polyline(mountain, glint, 1.6, true)
		canvas.draw_line(Vector2(17.5, -24), Vector2(17.5, -16), glint, 1.6, true)
	else:
		canvas.draw_set_transform(point + Vector2(17, -19), direction.angle())
		var arrow := PackedVector2Array([Vector2(0, -6), Vector2(7, 0), Vector2(0, 6)])
		canvas.draw_line(Vector2(-8, 0), Vector2(6, 0), glint, 2.5, true)
		canvas.draw_polyline(arrow, glint, 2.5, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0)
	landing(canvas, point, fade * (0.75 + 0.25 * pulse))
