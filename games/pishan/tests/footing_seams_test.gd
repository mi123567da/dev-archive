extends SceneTree
## Reproduce the measured contacts without moving the player or the camera.
## The probe sees the real, baked terrain and the summit's one-way ledge.
const SCENE := preload("res://maps/painted_map.tscn")
const Feedback := preload("res://character/visual_v2/hero_motion_feedback.gd")
var errors := 0
var cases := 0
var foot := CharacterBody2D.new()
var art := Feedback.new()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok:bool, label:String) -> void:
	cases += 1
	if not ok:
		errors += 1
		printerr("FAIL ", label)

func _sample(pos:Vector2, on_ground:=true) -> Vector3:
	foot.position = pos
	return art.sample_floor(foot,on_ground)

func _run() -> void:
	var level := SCENE.instantiate()
	root.add_child(level)
	foot.collision_layer = 0
	foot.collision_mask = level.player.collision_mask
	foot.floor_max_angle = level.player.floor_max_angle
	root.add_child(foot)
	foot.add_child(art)
	await physics_frame
	await physics_frame
	var original:Vector2 = level.player.position
	# Lower ramp seen from underneath an overlapping one-way surface.
	var under := _sample(Vector2(7439.313,787.6243))
	_check(under.y > 14.4 and under.y < 14.9, "used a shelf above the player")
	_check(absf(under.x+0.97)<0.01 and absf(under.z+0.97)<0.01, "lower ramp grade")
	# First the centre, then a corner, looks through the narrow gap.
	var peak := _sample(Vector2(7466.974,772.424))
	_check(peak.y>=0 and peak.y<0.3, "centre fell through the seam")
	_check(absf(peak.x)<0.02 and absf(peak.z)<0.02 and art._shadow_width>14.9, "seam broke contact")
	var outer := _sample(Vector2(7480.3833,772.424))
	_check(absf(outer.y-outer.x*18)<0.3, "toe sank into the next step")
	_check(absf(outer.z)<0.01 and art._shadow_width>14.9, "far side of the seam")
	# A real end has no continuation at the same height.
	var lip := _sample(Vector2(7525.8833,772.4252))
	_check(lip.is_zero_approx() and absf(art._shadow_width-7.5)<0.02, "ledge overhang")
	_check(art._shadow_at.x < -7.4, "shadow on unsupported side of ledge")
	# Ray through the exact shared vertex of two west stair triangles.
	var bend := _sample(Vector2(4059.88257,1987.25879))
	_check(absf(bend.y-16.092)<0.1 and art._shadow_width>15, "lost west stair")
	_check(absf(bend.x-1.066)<0.01 and absf(bend.z-0.357)<0.01, "one grade took over both sides")
	var descent := _sample(Vector2(4070.008545,1999.49829))
	_check(absf(descent.x-0.497)<0.01 and art.toe_adjustment.y==0.0, "toe affected walking or downhill side")
	_check(absf(descent.y-19.0*(descent.x+art.toe_adjustment.x)+4.79)<0.1, "extended toe went through the inside bend")
	# Both corners have reached the shallow grade. Only the rear toe
	# still crosses the steeper section of the same solid stair.
	for probe in [Vector3(4074.32153,2003.1394,4.454),Vector3(4074.53271,2003.20325,4.264)]:
		var late := _sample(Vector2(probe.x,probe.y))
		_check(absf(late.x-0.357)<0.01 and absf(late.y-20.0*(late.x+art.toe_adjustment.x)+probe.z)<0.12, "push-off beyond the collision box")
	_check(_sample(foot.position,false).is_zero_approx() and art._shadow_width==0 and art.toe_adjustment.is_zero_approx(), "airborne shadow")
	_check(_sample(Vector2(-100,-100)).is_zero_approx() and art._shadow_width==0, "empty ground")
	_check(level.player.position==original, "visual probe moved player")
	root.remove_child(foot)
	foot.free()
	level.queue_free()
	await process_frame
	print("FOOTING_SEAMS checks=%d errors=%d" % [cases,errors])
	quit(0 if errors==0 else 1)
