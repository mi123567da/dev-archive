extends Node2D
# The passive trial object cannot walk. Its broken bronze rim separates from the jade seal.
var age := 0.0
const LIFE := 0.4
var sword := false
func _physics_process(dt: float) -> void:
	age+=dt
	if age>=LIFE: queue_free()
	else: queue_redraw()

func _draw() -> void:
	var t := clampf(age/LIFE,0,1)
	var ease := smoothstep(0.0,1.0,t)
	var fade := 1.0-smoothstep(0.22,1.0,t)
	for i in 6:
		var a := TAU*i/6
		var dir := Vector2.from_angle(a)
		var fall := 9.0*t*t - sin(t*PI)*float(i%3)*3
		var offset := dir*(9.0+3.0*(i%2))*ease+Vector2(0,fall)
		var arc_start := a-0.5+ease*(0.6 if i%2 else -0.7)
		sink.draw_arc(offset,29,arc_start,arc_start+1,12,Color("091921",fade),6,true)
		sink.draw_arc(offset,29,arc_start,arc_start+1,12,Color("e8b16a",fade),3,true)
		var local := offset+dir*(16+7*ease)
		var u := Vector2.from_angle(a+ease*(2+i%3))
		var v := u.orthogonal()
		sink.draw_colored_polygon(PackedVector2Array([local-u*10,local-v*8,local+u*9,local+v*8]),Color("8cc9f5" if sword else "60ccb3",fade))
	sink.draw_circle(Vector2(0,12*ease),10.0*(1.0-ease),Color("ffedbd",fade))


var sink = preload("res://render_sink.gd").new()
