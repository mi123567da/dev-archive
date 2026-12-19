extends RefCounted
## Template for a single review room. The first two vertices always match
## the original motor's solid top. Detail strips are confined below it.
const PINE := preload("res://maps/bow_bridge/pine.png")
const FERN := preload("res://assets/map/foothill-courtyard/botanical/fern.png")
const STARTS := [170,428,1010]

static func profile(x: int, width: float) -> PackedVector2Array:
	var shape := PackedVector2Array([Vector2.ZERO,Vector2(width,0)])
	match x:
		170:
			# The lotus crown peaks 152 px above the floor, directly underneath.
			for j in range(36,-1,-1):
				var t := j/36.0
				var q := (t-0.415)/0.58
				shape.append(Vector2(t*width,11+29*pow(absf(q),2.3)+1.4*cos(t*16)))
		428:
			shape.append_array(PackedVector2Array([Vector2(width-4,17),Vector2(width-19,26),
				Vector2(width-26,40),Vector2(104,49),Vector2(92,45),Vector2(73,50),
				Vector2(27,38),Vector2(19,29),Vector2(4,24)]))
		1010:
			shape.append_array(PackedVector2Array([Vector2(width-2,12),Vector2(124,13),
				Vector2(124,22),Vector2(91,23),Vector2(91,34),Vector2(51,34),
				Vector2(46,43),Vector2(18,42),Vector2(17,36),Vector2(6,33)]))
	return shape

static func paint(c: Node2D, slab: Rect2, palette: Dictionary) -> void:
	var x := int(slab.position.x)
	var w := slab.size.x
	var hull := profile(x,w)
	if x == 170:
		var uv := PackedVector2Array()
		for pt in hull: uv.append(Vector2(pt.x/w,pt.y/49.0))
		c.draw_polygon(hull,PackedColorArray([Color("c4d2ac")]),uv,PINE)
		var contour := hull.slice(2)
		c.draw_polyline(contour,Color("102831"),3.2,true)
		for lane in 3:
			var bark := PackedVector2Array()
			for pt in contour:
				var f := 0.36+0.235*lane
				bark.append(Vector2(pt.x,pt.y*f+sin(pt.x*0.11+lane)*1.55))
			c.draw_polyline(bark,Color("352d24"),2.25,true)
			c.draw_polyline(bark,Color("c5965f"),0.8,true)
		for i in [0,1]:
			var origin := Vector2(3,12) if i==0 else Vector2(w-4,18)
			var hand := -1 if i==0 else 1
			for j in 3:
				var twig := PackedVector2Array([origin,origin+Vector2(hand*3,11),
					origin+Vector2(hand*(8+j*3),17+j*3),origin+Vector2(hand*(20+j*2),22+7*j)])
				c.draw_polyline(twig,Color("22382d"),5.0-j,true)
				c.draw_polyline(twig,Color("b58b53"),1.2,true)
		c.draw_texture_rect(FERN,Rect2(-8,-14,45,18),false,Color("dce5ba"))
		c.draw_texture_rect(FERN,Rect2(w-54,-18,58,24),false)
	else:
		c._paint_rock(hull,slab.size,palette)
		if x == 428:
			for shift in [0,45,86,123]:
				c.draw_texture_rect(FERN,Rect2(shift,-10,47,19),false,Color("c3e998"))
			c.draw_texture_rect(FERN,Rect2(21,-22,71,29),false)
			for i in 14:
				var p := Vector2(3+i*12,4)
				var end := p + Vector2(4.2*cos(i*1.7),9+13*(1+sin(i*2.7)))
				c.draw_polyline(PackedVector2Array([p,p.lerp(end,0.6)+Vector2(1.7,0),end]),Color("4a744e"),2.5,true)
				c.draw_line(p,end,Color("9bc477"),0.8,true)
		else:
			c.draw_polyline(hull.slice(2),Color("4c6968"),2.5,true)
			for cut in [Vector2(48,39),Vector2(91,29),Vector2(124,17)]:
				var seam := PackedVector2Array([Vector2(cut.x-4,2),Vector2(cut.x+2,7),cut])
				c.draw_polyline(seam,Color("0b2228"),4.5,true)
				c.draw_polyline(seam,Color("9abcb3"),0.95,true)
				c.draw_line(Vector2(cut.x-23,6),Vector2(cut.x-5,6),Color("b2b994"),1.7,true)
	c._contact_light(w,palette.rim)
