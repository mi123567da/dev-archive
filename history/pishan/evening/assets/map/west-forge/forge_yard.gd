extends RefCounted
## Static painted surfaces of the west forge yard: smoked kiln brick, rammed
## earth, charcoal ash, old timber and the forge-bench metal. Drawn from the
## chapter's _draw() between the mountain panorama and the gameplay props, so
## workers, anvil, gate and every hint keep drawing on top.

const BRICK := preload("res://assets/map/west-forge/kiln-brick.png")
const EARTH := preload("res://assets/map/west-forge/rammed-earth.png")
const BEAM := preload("res://assets/map/west-forge/smoked-beam.png")
const POST := preload("res://assets/map/west-forge/old-post.png")
const METAL := preload("res://assets/map/west-forge/forge-metal.png")
const ASH := preload("res://assets/map/west-forge/coal-ash.png")
const FURNACE := preload("res://assets/map/districts_v2/forge-furnace.png")
const FURNACE_RECT := Rect2(906, 371, 214, 149)

const FLOOR_TOP := 520.0
const SMOKE := Color(0.46, 0.4, 0.36)
const SOOT := Color(0.33, 0.29, 0.27)
const GROUND := Color(0.6, 0.53, 0.47)
const SHADE := Color(0.3, 0.27, 0.26)


static func draw(canvas: CanvasItem, heat := 0.56) -> void:
	_ground(canvas)
	_west_shed(canvas)
	_forge_wall(canvas,heat)
	_store_shed(canvas)


## Tiles `tex` over `area` with an optional scale, clipping the last row/column
## by region so no repeat flag is needed on the chapter node.
static func tile(canvas: CanvasItem, tex: Texture2D, area: Rect2, scale := 1.0, tint := Color.WHITE) -> void:
	var step := tex.get_size() * scale
	var y := area.position.y
	while y < area.end.y - 0.5:
		var h := minf(step.y, area.end.y - y)
		var x := area.position.x
		while x < area.end.x - 0.5:
			var w := minf(step.x, area.end.x - x)
			canvas.draw_texture_rect_region(tex, Rect2(x, y, w, h), Rect2(Vector2.ZERO, Vector2(w, h) / scale), tint)
			x += w
		y += h


static func _ground(canvas: CanvasItem) -> void:
	# Trodden rammed earth, darker toward the camera-facing edge.
	tile(canvas, EARTH, Rect2(0, FLOOR_TOP, 3000, 190), 0.75, GROUND)
	canvas.draw_rect(Rect2(0, FLOOR_TOP, 3000, 6), Color(0.16, 0.13, 0.12, 0.55))
	# Charcoal and cold ash kicked along the yard line.
	for x in [40.0, 520.0, 860.0, 1160.0, 1600.0, 2190.0, 2600.0]:
		canvas.draw_texture_rect(ASH, Rect2(x, FLOOR_TOP - 12, 300, 21), false)


static func _post(canvas: CanvasItem, x: float, top: float, width := 30.0) -> void:
	tile(canvas, POST, Rect2(x - width * 0.5, top, width, FLOOR_TOP - top), width / POST.get_width())


static func _beam(canvas: CanvasItem, from_x: float, to_x: float, y: float, height := 22.0) -> void:
	tile(canvas, BEAM, Rect2(from_x, y, to_x - from_x, height), height / BEAM.get_height())


## West workshop where the workers are held: a low smoked brick wall under a
## lean-to beam. Kept below the 西峰工坊 label and left of the prison gate.
static func _west_shed(canvas: CanvasItem) -> void:
	tile(canvas, BRICK, Rect2(60, 452, 560, 68), 0.53, SMOKE)
	canvas.draw_rect(Rect2(60, 446, 560, 6), Color(0.2, 0.17, 0.15))
	for x in [80.0, 360.0, 605.0]:
		_post(canvas, x, 330)
	_beam(canvas, 40, 640, 322)


## Behind 公冶衡's furnace: a soot-blackened kiln-brick wall and a forge bench
## with a hammered metal top beside the anvil. Kept low so the furnace art,
## the coal bed and the rhythm bar stay clear.
static func _forge_wall(canvas: CanvasItem, heat: float) -> void:
	tile(canvas, BRICK, Rect2(780, 404, 500, 116), 0.53, SOOT)
	# Smoke staining fades up the wall.
	canvas.draw_rect(Rect2(780, 404, 500, 20), Color(0.08, 0.06, 0.05, 0.45))
	canvas.draw_rect(Rect2(780, 398, 500, 6), Color(0.18, 0.15, 0.13))
	# Matte backing and diagonal braces sit behind the 520 px contact plane.
	canvas.draw_rect(Rect2(788,342,484,62),Color("13242d99"))
	for side in [-1,1]:
		var at := Vector2(1030 + 232*side,395)
		var end := at + Vector2(-63*side,-54)
		canvas.draw_line(at,end,Color("14222b"),16,true)
		canvas.draw_line(at,end,Color("765038"),10,true)
		canvas.draw_line(at+Vector2(0,2),end+Vector2(0,2),Color("bc9066"),1.4,true)
	_post(canvas, 790, 336, 26)
	_post(canvas, 1270, 336, 26)
	_beam(canvas, 765, 1290, 324, 22)
	canvas.draw_rect(Rect2(765,344,525,4),Color("19282ded"))
	for x in [790.0,1270.0]:
		for y in [348,363,499]:
			tile(canvas, METAL,Rect2(x-15,y,30,7),0.45)
			canvas.draw_circle(Vector2(x-8,y+3),1.6,Color("dcb976"))
			canvas.draw_circle(Vector2(x+8,y+3),1.6,Color("dcb976"))
	# Forge bench: worn timber legs, polished metal top.
	_beam(canvas,1170,1276,482,16)
	for x in [1178.0, 1262.0]:
		_post(canvas, x, 482, 10)
	tile(canvas, METAL, Rect2(1160, 472, 118, 12), 0.5)
	canvas.draw_line(Vector2(1162,473),Vector2(1276,473),Color("a2c7c7").lerp(Color("ebae70"),heat),2)
	canvas.draw_texture_rect(FURNACE, FURNACE_RECT, false,Color("709eb4").lerp(Color.WHITE,heat))
	# Restrict the cool occlusion to the firebox. Keep the anvil readable.
	var shade := Color("102838",0.93*(1.0-heat))
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(949,490),Vector2(950,465),
		Vector2(958,454),Vector2(974,450),Vector2(1003,450),Vector2(1017,455),
		Vector2(1024,466),Vector2(1025,490)]),shade)
	for i in 5:
		canvas.draw_line(Vector2(954+i*14,488),Vector2(956+i*14,482),Color("5f7579",shade.a),1.8)


## The long timber store and stone-gate bay (was a dark placeholder block).
static func _store_shed(canvas: CanvasItem) -> void:
	# Interior shade keeps gold labels, beams and the gate readable on it.
	tile(canvas, EARTH, Rect2(1360, 276, 1400, 244), 0.9, SHADE)
	# Soot under the eaves and a kiln-brick plinth along the foot.
	for i in 4:
		canvas.draw_rect(Rect2(1360, 276 + i * 12, 1400, 12), Color(0.06, 0.05, 0.04, 0.5 - i * 0.11))
	tile(canvas, BRICK, Rect2(1360, 486, 1400, 34), 0.53, SOOT)
	for x in [1420.0, 1780.0, 2270.0, 2740.0]:
		_post(canvas, x, 262)
	_beam(canvas, 1340, 2770, 252, 26)
