extends Node2D
## Purely visual residue. The original body and its collision still leave on the hit frame.
var pieces: Array = []
var facing := 1.0
var age := 0.0
const LIFETIME := 0.42

func _physics_process(dt: float) -> void:
	age += dt
	if age >= LIFETIME:
		queue_free()
	else:
		queue_redraw()

func _draw() -> void:
	sink.draw_set_transform(Vector2.ZERO,0,Vector2(facing,1))
	for i in pieces.size():
		var part: Array = pieces[i]
		var t := clampf(age / LIFETIME, 0.0, 1.0)
		var u := smoothstep(float(i % 3)*0.045,1.0,t)
		var side := -1.0 if i % 2 == 0 else 1.0
		var p: Vector2 = part[1]
		var lift := maxf(0.0, -p.y - 3.0)
		p.x += side * (5.0 + float(i % 4) * 3.0) * u
		p.y += lift * u * u - sin(u * PI) * (2.0 + float(i % 3) * 2.5)
		var a: float = part[2] + u * side * (0.42 + float(i % 4) * 0.29)
		sink.draw_mesh(part[0], null, Transform2D(a,Vector2(part[3],1),0,p),Color(1,1,1,1.0-smoothstep(0.2,1,t)))
	sink.draw_set_transform(Vector2.ZERO)


var sink = preload("res://render_sink.gd").new()
