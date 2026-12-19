extends Node2D
## Drawn in world units, independently of the current body or weapon artwork.
const LIFT_SECONDS := 0.17
const CONTACT_SECONDS := 0.21

var _marks: Array[Dictionary] = []
var _last := Vector2.INF
var _on_floor := false
var detail:=0
var lift_left := 0.0
var contact_left := 0.0
var _lift_origin := Vector2.ZERO
var _contact_origin := Vector2.ZERO
var _contact_strength := 0.0

func advance(delta: float, jumped: bool, impact_speed: float) -> void:
	var needs_redraw := lift_left > 0.0 or contact_left > 0.0
	lift_left = maxf(0.0, lift_left - delta)
	contact_left = maxf(0.0, contact_left - delta)
	if jumped:
		lift_left = LIFT_SECONDS
		_lift_origin = global_position
		needs_redraw = true
	if impact_speed >= 100.0:
		contact_left = CONTACT_SECONDS
		_contact_origin = global_position
		_contact_strength = remap(clampf(impact_speed, 100.0, 650.0), 100.0, 650.0, 0.58, 1.0)
		needs_redraw = true
	if needs_redraw:
		queue_redraw()

func contact_trail(foot:Vector2, velocity:Vector2, grounded:bool, dash:bool, delta:float) -> void:
	var distance := foot.distance_to(_last)
	if distance > 115.0 or detail==2: _marks.clear()
	if _on_floor != grounded or grounded or not _marks.is_empty(): queue_redraw()
	_on_floor = grounded
	for i in range(_marks.size()-1,-1,-1):
		_marks[i].age += delta
		if _marks[i].age > 0.23: _marks.remove_at(i)
	if detail==2 or distance>115.0 or not grounded or absf(velocity.x)<275.0:
		_last=foot
	elif distance > (19.0 if dash else 63.0):
		_marks.append({"at":foot,"age":0.0,"side":signf(velocity.x),"dash":dash})
		_last=foot

func clear() -> void:
	_marks.clear()
	_last=Vector2.INF
	queue_redraw()
	if lift_left > 0.0 or contact_left > 0.0:
		lift_left = 0.0
		contact_left = 0.0
		queue_redraw()

func _draw() -> void:
	if _on_floor:
		draw_set_transform(Vector2(0,-1),0,Vector2(1,0.18))
		draw_circle(Vector2.ZERO,18.0,Color("07142174"),true,-1,true)
		draw_set_transform(Vector2.ZERO)
	for m in _marks:
		var u:float=m.age/0.23
		var a:Vector2=to_local(m.at)
		for j in (3 if detail==0 else 1):
			var pt:=a+Vector2(-float(m.side)*(5.0+u*(14.0+j*7)), -2.0-(4+j*3)*sin(u*2.25))
			draw_line(pt,pt+Vector2(float(m.side)*(4+j*2),2),Color(1.0,0.84,0.5,(1.0-u)*0.78),1.7,true)
		if m.dash and detail==0:
			for j in 2:
				var tip:=a-Vector2(0,16+j*18)
				draw_line(tip,tip-Vector2(float(m.side)*(26+u*44),-4),Color(0.71,0.92,1.0,(1.0-u)*0.72),2.1,true)
	if detail==2: return
	if lift_left > 0.0:
		var fade := lift_left / LIFT_SECONDS
		var foot := to_local(_lift_origin)
		for side in [-1.0, 1.0]:
			var tip := foot + Vector2(side * (11.0 + 8.0 * (1.0 - fade)), -5.0 + 8.0 * (1.0 - fade))
			draw_line(tip - Vector2(side * 2.0, 11.0), tip, Color(0.69, 0.83, 0.91, 0.53 * fade), 1.5, true)
	if contact_left > 0.0:
		var fade := contact_left / CONTACT_SECONDS
		var foot := to_local(_contact_origin)
		var spread := (1.0 - fade) * 19.0 * _contact_strength
		for side in [-1.0, 1.0]:
			var inner := foot + Vector2(side * (7.0 + spread), -2.0)
			var outer := inner + Vector2(side * (12.0 + spread * 0.4), -4.0)
			draw_line(inner, outer, Color(0.76, 0.81, 0.86, fade * 0.67 * _contact_strength), 2.4, true)
			draw_circle(outer + Vector2(side * 4.0, -4.0), 1.6, Color(0.78, 0.86, 0.91, fade * 0.48), true, -1.0, true)
