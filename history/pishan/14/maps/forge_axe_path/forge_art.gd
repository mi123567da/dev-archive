extends RefCounted
## Painted decoration only. All positions below are local to the original bodies.
const MASONRY := preload("res://assets/map/districts_v2/forge-furnace.png")
const GRANITE := preload("res://assets/map/huashan/rock-material.png")
const PINE := preload("res://maps/bow_bridge/pine.png")
const HEMP := preload("res://maps/bow_bridge/hemp.png")
const POST := preload("res://assets/map/west-forge/old-post.png")
const IRON := preload("res://assets/map/west-forge/forge-metal.png")
const BRICK := preload("res://assets/map/west-forge/kiln-brick.png")
const AXE := preload("res://assets/keepsakes/axe.png")
const SUPPORT := preload("res://maps/painted_scene_props.gd")
const INK := Color("100f1b")
const FIRE := Color("ffc070")
# Hand-painted granite faces from the foot and the neck of the kiln.
const FACES := [Rect2(317,780,170,72), Rect2(580,780,112,78),
		Rect2(420,266,145,45), Rect2(880,810,145,68), Rect2(440,148,121,63)]


class KilnBase extends Node2D:
	var width := 0.0
	var drop := 0.0

	func _init(map: Node2D) -> void:
		# The west scenery loads on demand. Match its anchor before the first frame.
		z_as_relative = false
		z_index = -2
		for district: Dictionary in map.hd_art.manifest_data.districts:
			if district.id != "west":
				continue
			for prop: Dictionary in district.get("props", []):
				if prop.id == "forge_furnace":
					_fit(map, prop)
					return

	func _fit(map: Node2D, prop: Dictionary) -> void:
		var anchor: Vector2 = map.landmark_position(prop.anchor)
		var center := anchor.x + float(prop.offset[0])
		var half := float(prop.height_world) * MASONRY.get_size().aspect() * 0.5
		var base := SUPPORT.sample_support_surface(map.map_data, "mountain", center, anchor.y)
		var edge := SUPPORT.sample_support_surface(map.map_data, "mountain", center-half, anchor.y)
		if base.is_empty() or edge.is_empty():
			return
		var bottom := float(base.y) + float(prop.get("base_embed_world", 0))
		drop = float(edge.y) - bottom
		width = half * 1.04
		position = Vector2(center-half+8, bottom-6)

	func _draw() -> void:
		if drop <= 0:
			return
		var foot := Vector2(width, 6)
		var toe := Vector2(-4, drop+10)
		draw_line(toe, foot, Color("170f17b5"), 7, true)
		var outline := PackedVector2Array([Vector2.ZERO, Vector2(width,0),foot,toe])
		draw_colored_polygon(outline, Color("b3b2c0"),
				PackedVector2Array([Vector2.ZERO,Vector2(1,0),Vector2(1,0.18),Vector2(0,0.96)]), BRICK)
		draw_line(Vector2(0,5), Vector2(width,5), Color("100a14a6"), 5, true)
		draw_line(toe, foot, Color("2b1719ac"), 2.5, true)


class Craft extends Node2D:
	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	func rivet(at: Vector2) -> void:
		draw_circle(at, 2.45, INK, true, -1, true)
		draw_circle(at, 1.8, Color("a66939"), true, -1, true)
		draw_circle(at-Vector2(0.35,0.65), 1.0, Color("ffdb85"), true, -1, true)

	func slab(at: Vector2, width: float, depth: float, index: int) -> void:
		var face: Rect2 = FACES[index % FACES.size()]
		# Shallow chipped tread over a deeper, cool stone riser.
		draw_set_transform(at)
		var rim := PackedVector2Array([Vector2(-1,3),Vector2(2,0),Vector2(width-1,-2),
				Vector2(width+1,1),Vector2(width,depth-2),Vector2(width-2,depth),
				Vector2(2,depth+1),Vector2(-1,depth-2)])
		var uv := PackedVector2Array()
		for pt in rim:
			uv.append((face.position + pt / Vector2(width,depth) * face.size) / MASONRY.get_size())
		draw_colored_polygon(rim, Color("b4c2d5"), uv, MASONRY)
		rim.append(rim[0])
		draw_polyline(rim, INK, 1.15, true)
		draw_line(Vector2(1,depth-1),Vector2(width-1,depth-2),Color("24192692"),2,true)
		var nose := Vector2(1,2)
		var far := Vector2(width,0)
		draw_line(nose,far,Color("d4ba96"),2.8,true)
		draw_line(nose+Vector2(0,1),nose.lerp(far,0.48+0.11*(index%4)),Color("ffe2ab"),1.0,true)
		draw_line(nose+Vector2(0,2),nose+Vector2(0,6+index%3),Color("c59b82"),1.2,true)
		draw_set_transform(Vector2.ZERO)


class Stairs extends Craft:
	var span: Vector2
	var post := Vector2.ZERO

	func _init(a: Vector2, b: Vector2, map: Node2D, at_forge: bool) -> void:
		position = a
		span = b-a
		if at_forge:
			# Keep the old road visible between the censer and the firebox.
			var x := span.x * 0.63
			var ground := SUPPORT.sample_support_surface(map.map_data, "mountain", a.x+x, a.y)
			if not ground.is_empty():
				post = Vector2(x, float(ground.y)-a.y)

	func _draw() -> void:
		if post != Vector2.ZERO:
			_pier()
		var count := roundi(span.x/24.0)
		var step := span/count
		# A continuous pine stringer under the separate stone treads.
		draw_set_transform(Vector2(0,9), span.angle())
		var length := span.length()
		var bays := ceili(count/6.0)
		var bay := length/bays
		if post == Vector2.ZERO:
			# Leave the forge clear. Bind the long, exposed span with hemp.
			for i in range(2,bays-1):
				_sling(i*bay,bay,15.0+4*(i%3))
		for i in bays:
			var x := i*bay
			draw_texture_rect(PINE,Rect2(x,0,bay+0.5,17),false,Color("efc9aa"))
			draw_rect(Rect2(x,0,bay,4),Color("180c17b0"))
			draw_rect(Rect2(x,15,bay,2.5),INK)
		for i in bays+1:
			if i == 0:
				continue
			var x := clampf(i*bay,6,length-9)
			draw_rect(Rect2(x-6,1,12,18),INK)
			draw_texture_rect(IRON,Rect2(x-5,1,10,17),false)
			draw_line(Vector2(x-4,17),Vector2(x+4,17),Color("b18151"),1.2,true)
			rivet(Vector2(x,11))
		draw_set_transform(Vector2.ZERO)
		for i in count:
			slab(i*step+Vector2(0, step.y*0.45), step.x+0.4, 15, i)

	func _pier() -> void:
		var cap := Vector2(post.x,post.x * span.y / span.x + 13)
		for side in [-1,1]:
			var arm := cap+Vector2(33*side, 8+33*side*span.y/span.x)
			var base := cap+Vector2(0,37)
			draw_set_transform(base,(arm-base).angle())
			draw_texture_rect(PINE,Rect2(0,-4,base.distance_to(arm),8),false,Color("b9a49a"))
		draw_set_transform(Vector2.ZERO)
		draw_texture_rect(POST, Rect2(cap.x-7,cap.y,14,post.y-cap.y),false)
		draw_line(cap-Vector2(6,0),post-Vector2(6,0),Color("bf9266a9"),1,true)
		for point in [post-Vector2(0,13),cap+Vector2(0,32)]:
			draw_texture_rect(IRON,Rect2(point.x-8,point.y-4,16,8),false)
			rivet(point)
		slab(post-Vector2(12,9),24,10,0)

	func _sling(x: float, width: float, sag: float) -> void:
		var a := Vector2(x,13)
		for i in 12:
			var t := (i+1)/12.0
			var b := Vector2(x+width*t,13+4*sag*t*(1.0-t))
			draw_line(a,b,INK,4.5,true)
			var dy := Vector2(0,1.8)
			var u := (i%3)/3.0
			draw_colored_polygon(PackedVector2Array([a-dy,b-dy,b+dy,a+dy]),Color("d9b187"),
					PackedVector2Array([Vector2(u,0),Vector2(u+0.33,0),Vector2(u+0.33,1),Vector2(u,1)]),HEMP)
			a = b


class Seal extends Craft:
	var emblem: Texture2D

	func _ready() -> void:
		super()
		# The keepsake is drawn at one eighth of its original size here.
		var image := AXE.get_image()
		image.generate_mipmaps()
		emblem = ImageTexture.create_from_image(image)
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		# A short timber shoe catches the flat foot of the blocked end.
		draw_texture_rect(PINE,Rect2(-39,42,80,14),false,Color("c0a187"))
		for x in [-29,28]:
			draw_texture_rect(IRON,Rect2(x-5,42,10,15),false)
			rivet(Vector2(x,50))
		var edge := PackedVector2Array([
			Vector2(-40,40),Vector2(-43,29),Vector2(-37,18),Vector2(-41,14),
			Vector2(-39,-11),Vector2(-33,-16),Vector2(-30,-30),Vector2(-18,-42),
			Vector2(-4,-40),Vector2(7,-47),Vector2(25,-41),Vector2(28,-33),
			Vector2(36,-29),Vector2(41,-12),Vector2(37,3),Vector2(42,11),
			Vector2(39,22),Vector2(42,35),Vector2(36,44),Vector2(-25,44)])
		var uv := PackedVector2Array()
		for pt in edge:
			uv.append((Vector2(321,226) + pt*3.7) / GRANITE.get_size())
		draw_colored_polygon(edge, Color(1.23,1.16,1.0), uv, GRANITE)
		edge.append(edge[0])
		draw_polyline(edge,INK,2.8,true)
		draw_polyline(edge.slice(4,10),Color("96b7c6"),1.4,true)
		draw_polyline(edge.slice(10,14),Color("c6a476"),1.35,true)
		draw_polyline(edge.slice(16,20),Color("ffac52"),1.5,true)
		# Branches taper away from a hot axe strike in the basalt.
		_crack([Vector2(-3,-4),Vector2(-6,-12),Vector2(4,-28),Vector2(1,-30),
				Vector2(5,-35),Vector2(7,-45)],2.9)
		_crack([Vector2(-1,-2),Vector2(-5,11),Vector2(2,19),Vector2(-4,23),
				Vector2(-6,29),Vector2(-12,31),Vector2(-9,43)],3.4)
		_crack([Vector2(3,-30),Vector2(13,-31),Vector2(17,-23),Vector2(21,-20),
				Vector2(25,-23),Vector2(31,-22),Vector2(34,-25)],1.5)
		_crack([Vector2(-4,-10),Vector2(-16,-15),Vector2(-16,-12),Vector2(-20,-14),
				Vector2(-26,-9),Vector2(-34,-9),Vector2(-38,-7)],1.8)
		_crack([Vector2(1,18),Vector2(10,20),Vector2(15,18),Vector2(14,16),
				Vector2(24,14),Vector2(27,9),Vector2(32,11),Vector2(39,8)],2.0)
		_crack([Vector2(-9,32),Vector2(-20,26),Vector2(-26,29),Vector2(-34,24)],1.0)
		draw_texture_rect(emblem,Rect2(-29,-26,59,59),false,Color("080c1a"))
		draw_texture_rect(emblem,Rect2(-28,-29,59,59),false)

	func _crack(line: PackedVector2Array, thickness: float) -> void:
		draw_polyline(line, Color("e7531144"), thickness*3.1, true)
		draw_polyline(line, Color("4d170d"), thickness*1.9, true)
		for i in range(1,line.size()):
			var w := thickness * (1.0-0.68*i/line.size())
			draw_line(line[i-1],line[i],Color("ff7820"),w*1.9,true)
			draw_line(line[i-1],line[i],Color("fff09c"),w*0.8,true)


static func make_sign(parent: Node2D) -> Label:
	var sign := Label.new()
	sign.name = "ShortcutSign"
	sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Oversample the glyphs for the 1.98x exploration camera.
	sign.add_theme_font_size_override("font_size", 45)
	sign.scale = Vector2.ONE / 3.0
	sign.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("0b1a2bf5")
	plate.set_corner_radius_all(12)
	plate.set_border_width_all(2)
	plate.set_content_margin_all(9)
	plate.content_margin_left = 30
	plate.content_margin_right = 30
	plate.shadow_color = Color("060b13ad")
	plate.shadow_size = 7
	plate.shadow_offset = Vector2(0,5)
	sign.add_theme_stylebox_override("normal", plate)
	parent.add_child(sign)
	return sign


static func set_sign(sign: Label, center: Vector2, opened: bool) -> void:
	var plate: StyleBoxFlat = sign.get_theme_stylebox("normal")
	plate.border_color = Color("81d4c3") if opened else FIRE
	sign.add_theme_color_override("font_color",Color("bbffdf") if opened else Color("ffdfa4"))
	sign.text = "中峰近路  ↗" if opened else "斧纹试石 · 挥斧开路"
	sign.reset_size()
	sign.pivot_offset = sign.size * 0.5
	sign.position = center + Vector2(0,-137) - sign.pivot_offset
