extends Node2D
## Distant lamps in the well. No horizontal trim or interactive outlines.
const SHAFT := preload("res://maps/lotus/shaft.gdshader")
const CORDS := [[162,96,1.03,0.13,3],[247,146,0.58,0.24,2],[414,113,0.82,0.52,3],[471,163,0.43,0.63,2],[780,104,0.60,0.72,2],[868,87,0.92,0.82,3],[993,119,0.53,0.37,2],[1167,235,0.82,0.09,2]]
var stone := ShaderMaterial.new()
var halo := GradientTexture2D.new()
var t:=0.0
func _init() -> void:
	stone.shader=SHAFT
	var g:=Gradient.new()
	g.offsets=PackedFloat32Array([0.0,0.16,0.48,1.0])
	g.colors=PackedColorArray([Color("fff8b6b5"),Color("ffc4696c"),Color("ff913623"),Color("ff8f3300")])
	halo.gradient=g
	halo.width=128
	halo.height=128
	halo.fill=GradientTexture2D.FILL_RADIAL
	halo.fill_from=Vector2(.5,.5)
	halo.fill_to=Vector2(.5,1.0)
func phase(now:float)->void:
	t=now/12.0*TAU
	queue_redraw()

func _draw()->void:
	for entry in CORDS:
		var scale_factor:float=entry[2]
		var offset:float=entry[3]*TAU
		var drift:=sin(t+offset)*3.0
		var last:=Vector2(entry[0],-22)
		for i in int(entry[4]):
			var pt:=Vector2(entry[0]+drift*(i+1),entry[1]+i*85.0*scale_factor)
			draw_line(last,pt,Color("132f32c9"),2.4*scale_factor,true)
			draw_line(last+Vector2.RIGHT,pt+Vector2.RIGHT,Color("b59d669e"),1.0,true)
			last=pt
			_lamp(pt,scale_factor,offset+0.8*i)
		draw_line(last,last+Vector2(0,42)*scale_factor,Color("bd7347"),scale_factor*1.8,true)
		draw_circle(last+Vector2(0,29)*scale_factor,2.3*scale_factor,Color("efbb6e"),true,-1,true)
func _lamp(p:Vector2,s:float,lag:float)->void:
	var glow:=0.78+0.09*sin(2*t+lag)
	draw_set_transform(p,0.0,Vector2.ONE*s)
	draw_texture_rect(halo,Rect2(-60,-63,120,126),false,Color(1.0,.9,.9,glow))
	draw_colored_polygon(PackedVector2Array([Vector2(-10,-10),Vector2(-6,-18),Vector2(6,-18),Vector2(10,-10),Vector2(9,10),Vector2(5,16),Vector2(-5,16),Vector2(-9,10)]),Color("613c2b"))
	draw_colored_polygon(PackedVector2Array([Vector2(-8,-10),Vector2(-5,-14),Vector2(5,-14),Vector2(8,-10),Vector2(7,10),Vector2(4,13),Vector2(-4,13),Vector2(-7,10)]),Color("e79843"))
	draw_rect(Rect2(-3,-12,6,24),Color("ffe397"))
	for y in [-13,12]:
		draw_line(Vector2(-8,y),Vector2(8,y),Color("ab6739"),2,true)
	draw_line(Vector2(-6,-17),Vector2(6,-17),Color("c19961"),1.4,true)
	draw_texture_rect(halo,Rect2(-25,-31,50,62),false,Color(1,1,1,glow))
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
