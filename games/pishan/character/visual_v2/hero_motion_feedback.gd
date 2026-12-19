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
var _shadow_at := Vector2.ZERO
var _shadow_angle := 0.0
var _shadow_width := 0.0
const HALF_FOOTPRINT := 15.0
const PUSH_REACH := 19.0
const OPEN_STRIDE_REACH := 20.0
var toe_adjustment := Vector2.ZERO

# A 30 px collision box rests on its uphill corner. Sample under the centre
# and both corners rather than projecting the last slide normal past a step.
# Missing sides shorten the shadow. Never span a gap to a different tier.
func sample_floor(body:CharacterBody2D, grounded:bool) -> Vector3:
	_shadow_width = 0.0
	toe_adjustment = Vector2.ZERO
	if not grounded:
		return Vector3.ZERO
	var origin := body.global_position
	var min_up := cos(body.floor_max_angle)
	var space := body.get_world_2d().direct_space_state
	# A return flight can cross directly above the lower flight where both
	# meet a landing. The feet cannot be supported from inside the body.
	var ray := PhysicsRayQueryParameters2D.create(origin-Vector2(0,0.12),origin+Vector2(0,21),body.collision_mask,[body.get_rid()])
	var middle := space.intersect_ray(ray)
	if middle.is_empty() or middle.normal.y > -min_up:
		return Vector3.ZERO
	var centre:Vector2 = middle.position
	var depth := centre.y-origin.y
	var grade:float = middle.normal.x / -middle.normal.y
	# Reject a flat platform seen below a ledge. A legitimate bend can
	# differ from the local tangent, so allow several pixels at crests.
	var at_bend:=absf(depth - HALF_FOOTPRINT*absf(grade)) > 6.0
	var nearest:=depth
	var plane := Vector3(grade,depth,grade)
	var extent := Vector2(-HALF_FOOTPRINT,HALF_FOOTPRINT)
	var reach := HALF_FOOTPRINT*tan(body.floor_max_angle)+0.5
	var left_top:=INF
	for side in 2:
		var x:float = extent[side]
		ray.from = origin+Vector2(x,-0.12)
		ray.to = centre+Vector2(x,reach)
		var edge := space.intersect_ray(ray)
		if edge.is_empty() or edge.normal.y > -min_up:
			extent[side] = 0.0
			continue
		var rise:float = edge.position.y-centre.y
		# The rear toe reaches beyond the box. If its sampling corner
		# falls in a notch, look for the continuation of the level top
		# under the extended toe before following the ramp below it.
		if depth<=0.5 and absf(grade)<0.04 and rise>0.5 and absf(edge.normal.x)>0.35:
			var toe:=centre+Vector2(signf(x)*23.0,0)
			ray.from=toe-Vector2(0,0.48)
			ray.to=toe+Vector2(0,0.48)
			var beyond:=space.intersect_ray(ray)
			if not beyond.is_empty() and beyond.normal.y < -0.999:
				plane[2*side]=(beyond.position.y-centre.y)/(toe.x-centre.x)
				continue
		# At the lip of two adjoining treads the middle ray may see a
		# lower, overlapping flight. Both corners must touch nearly level
		# tops before we can use that higher line to place the feet.
		var edge_depth:float=edge.position.y-origin.y
		if absf(edge_depth)<=0.5 and absf(edge.normal.x)<=0.04:
			if side==0:
				left_top=edge_depth
			elif is_finite(left_top) and depth>maxf(left_top,edge_depth)+0.15:
				depth=0.5*(left_top+edge_depth)
				var across:=(edge_depth-left_top)/(2.0*HALF_FOOTPRINT)
				plane=Vector3(across,depth,across)
				extent=Vector2(-HALF_FOOTPRINT,HALF_FOOTPRINT)
				nearest=minf(left_top,edge_depth)
				break
		if absf(rise-grade*x)>6.0:
			# At a sharp fold accept a different tangent only if the two
			# lines meet inside this span and the join is really supported.
			var end_grade:float=edge.normal.x / -edge.normal.y
			var delta:=grade-end_grade
			var join:float=(rise-end_grade*x)/delta if absf(delta)>0.001 else INF
			if join/x < -0.02 or join/x > 1.02:
				extent[side] = 0.0
				continue
			var corner:=centre+Vector2(join,grade*join)
			ray.from=corner-Vector2(0,0.75)
			ray.to=corner+Vector2(0,0.75)
			var link:=space.intersect_ray(ray)
			if link.is_empty() or link.normal.y > -min_up:
				# A ray through a shared vertex may report a hidden edge
				# of the triangulation. Verify the tops either side of it.
				var connected:=true
				for sign_x in [-1.0,1.0]:
					var dx:float=sign_x*0.16
					var expected:=corner+Vector2(dx,dx*(end_grade if dx*x>0.0 else grade))
					ray.from=expected-Vector2(0,0.25)
					ray.to=expected+Vector2(0,0.25)
					var hit:=space.intersect_ray(ray)
					if hit.is_empty() or hit.normal.y > -min_up or absf(hit.position.y-expected.y)>0.1:
						connected=false
						break
				if not connected:
					extent[side] = 0.0
					continue
		plane[2*side] = rise/x
		nearest=minf(nearest,depth+rise)
		# At a steep inside bend the rear boot extends past the box.
		# Only change the push-off angle if the same rock continues
		# uphill under the toe. Keep the hip, shadow and walk plane.
		var slope:float=edge.normal.x / -edge.normal.y
		var uphill:=-slope*signf(x)
		var steep:=uphill>0.72
		if edge.rid==middle.rid and uphill>0.24 and (not steep or absf(slope-rise/x)>0.08):
			# As the heel leaves a steep section the leg extends. The
			# bend can then lie between the box corner and the tip.
			var reach_x:=signf(x)*(PUSH_REACH if steep else OPEN_STRIDE_REACH)
			var run:=absf(reach_x-x)
			var tip:Vector2=edge.position+Vector2(reach_x-x,-run*uphill)
			ray.from=tip-Vector2(0,0.32+run*(0.0 if steep else tan(body.floor_max_angle)-uphill))
			ray.to=tip+Vector2(0,0.32)
			var support:=space.intersect_ray(ray)
			if not support.is_empty() and support.rid==edge.rid and support.normal.y<=-min_up:
				var far_grade:float=support.normal.x/-support.normal.y
				var climb:float=edge.position.y-support.position.y
				var continuous:=climb>=run*uphill-0.05 and climb<=run*absf(far_grade)+0.05
				if -signf(x)*far_grade>0.72 and continuous:
					toe_adjustment[side]=(support.position.y-centre.y)/reach_x-rise/x
	if at_bend and nearest>0.5:
		toe_adjustment=Vector2.ZERO
		return Vector3.ZERO
	var span := extent.y-extent.x
	if span > 0.0:
		var left := plane.x*extent.x
		var right := plane.z*extent.y
		_shadow_angle = atan2(right-left,span)
		_shadow_at = Vector2((extent.x+extent.y)*0.5,depth+minf(0.0,(left+right)*0.5)+0.9)
		if is_zero_approx(extent.x) or is_zero_approx(extent.y):
			_shadow_at.y = depth+(left+right)*0.5+0.9
		_shadow_width = 0.5*span/cos(_shadow_angle)
	if absf(depth)<0.12 and maxf(absf(plane.x),absf(plane.z))<0.001:
		return Vector3.ZERO
	return plane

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
	_shadow_width = 0.0
	_last=Vector2.INF
	queue_redraw()
	if lift_left > 0.0 or contact_left > 0.0:
		lift_left = 0.0
		contact_left = 0.0
		queue_redraw()

func _draw() -> void:
	if _on_floor and _shadow_width>0.0:
		draw_set_transform(_shadow_at,_shadow_angle,Vector2(1,0.16))
		draw_circle(Vector2.ZERO,_shadow_width,Color("07142174"),true,-1,true)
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
