extends Node2D
## Keep the boards above a standing head even when walking uphill past a turn.
const ART:=preload("res://maps/terrain_v2/ridge_prop.gd")

func add_waypost(id:String,base:Vector2,text:String,text_side:=1) -> void:
	var post:=_anchor(id,base)
	ART.flag(post,Vector2(0,4),187.0,text_side)
	ART.signboard(post,text,Vector2(0,-120),123,30,15)

func add_fork(base:Vector2,directions:String) -> void:
	var post:=_anchor("ForkGuide",base)
	ART.flag(post,Vector2(0,5),232.0)
	ART.signboard(post,"旧射坛",Vector2(0,-161),125,31,16)
	ART.signboard(post,directions,Vector2(0,-121),151,51,14)

func add_altar(base:Vector2) -> void:
	var altar:=_anchor("BowAltar",base)
	ART.flag(altar,Vector2(-75,14),179.0,-1)
	ART.flag(altar,Vector2(22,3),168.0)
	ART.foot(altar,Vector2(-12,-19),92,29)
	ART.signboard(altar,"旧射坛 · 后羿弓",Vector2(-26,-136),175,34,15)

func _anchor(id: String, base: Vector2) -> Node2D:
	var anchor := Node2D.new()
	anchor.name = id
	anchor.position = base
	add_child(anchor)
	match id:
		"EastTurnWest":
			_grove(anchor, "repair_flight_026", -154.0, 0.34, true)
		"EastTurnEast":
			_grove(anchor, "repair_flight_027", 184.0, 0.41, false)
		"BowAltar":
			# Leave the target lantern and its pennant against clear sky.
			_grove(anchor, "east_summit", 314.0, 0.45, false)
	return anchor

func _grove(parent: Node2D, surface_id: String, dx: float, factor: float, mirrored: bool) -> void:
	# The switchbacks overlap in X. Use the appointed uphill arm for each tree.
	var body := get_node_or_null("../../" + surface_id)
	if body == null:
		return
	var surface: PackedVector2Array = body.get_meta(&"platform_points")
	var x := parent.position.x + dx
	var y := INF
	for i in range(1, surface.size()):
		var a := surface[i-1]
		var b := surface[i]
		if x >= minf(a.x,b.x) and x <= maxf(a.x,b.x) and a.x != b.x:
			y = remap(x,a.x,b.x,a.y,b.y)
			break
	if not is_finite(y):
		return
	var trees := Sprite2D.new()
	trees.texture = preload("res://maps/trail_design/east_wind/grove.png")
	# Root collar in the 640 x 437 illustration. The fine roots continue below it.
	trees.centered = false
	trees.offset = -Vector2(460 if mirrored else 180,383)
	trees.flip_h = mirrored
	trees.scale = Vector2.ONE * factor
	trees.position = Vector2(dx, y - parent.position.y + 2.0)
	trees.modulate = Color(0.84, 0.87, 0.94, 0.90)
	trees.z_as_relative = false
	trees.z_index = -2
	parent.add_child(trees)
