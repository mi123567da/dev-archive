extends Control
## Drawn over the left wash of the landscape, outside the menu's focus order.
var brush := SystemFont.new()
var seal := SystemFont.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	brush.font_names = PackedStringArray(["KaiTi", "楷体", "STKaiti", "Songti SC", "SimSun"])
	brush.font_weight = 700
	seal.font_names = PackedStringArray(["SimSun", "宋体", "Microsoft YaHei UI"])
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for font in [brush, seal]:
		font.oversampling = 2.0
		font.generate_mipmaps = true
	resized.connect(queue_redraw)

func _draw() -> void:
	var k := minf(size.x / 430.0, size.y / 146.0)
	if k <= 0.0: return
	draw_set_transform(Vector2(0, (size.y - 146.0*k)*0.5), 0.0, Vector2.ONE*k)
	var ivory := Color("ffefc2")
	var gold := Color("ecbd71")
	for i in 2:
		var pos := Vector2(3.0 + 130*i, 115.0 + 10*i)
		var glyph := "劈" if i == 0 else "山"
		draw_string(brush, pos+Vector2(4,6), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 139, Color("030c19a6"))
		draw_string_outline(brush, pos, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 139, 2, ivory)
		draw_string(brush, pos, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 139, ivory)
	draw_line(Vector2(290,38),Vector2(290,114),Color(gold,0.65),1.8,true)
	for i in 2:
		draw_string(brush,Vector2(312,67+i*47),"云" if i == 0 else "开",HORIZONTAL_ALIGNMENT_LEFT,-1,46,gold)
	draw_set_transform(Vector2(373,74)*k+Vector2(0,(size.y-146*k)*0.5), -0.07, Vector2.ONE*k)
	draw_rect(Rect2(0,0,25,47),Color("aa392c"),true,-1.0,true)
	draw_rect(Rect2(2,2,21,43),Color("f5b288"),false,1.0,true)
	draw_string(seal, Vector2(4,20),"华",HORIZONTAL_ALIGNMENT_LEFT,-1,17,ivory)
	draw_string(seal, Vector2(4,39),"山",HORIZONTAL_ALIGNMENT_LEFT,-1,17,ivory)
