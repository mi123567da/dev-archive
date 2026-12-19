extends SceneTree
# Run synthetic boundary inputs through the unaltered duel methods.
var du
var count=0
var failed=0
func _initialize():
	call_deferred("_run")
func check(ok, label):
	count+=1
	if not ok:
		failed+=1
		push_error(label)
	else:
		print("PASS ",label)
func wave(dx,height,s,verdict):
	du._start()
	du._set_beat("wave",1.0)
	# Midpoint maps exactly to x=407 and avoids roundoff in timer inversion.
	du.timer=0.5
	du.hero_pos=Vector2(407.0-dx,552-height)
	du.swing=s
	du._fight(0.0)
	var result="parry" if du.parries else ("hit" if du.health<5 else "safe")
	check(result==verdict,"wave x=%s height=%s swing=%s -> %s"%[dx,height,s,result])
func bolt(dx,height,expect_hit):
	du._start()
	du.x_marks=PackedFloat32Array([400])
	du.hero_pos=Vector2(400+dx,552-height)
	du._set_beat("bolt",0.42)
	check((du.health==4)==expect_hit,"bolt x=%s height=%s hp=%s"%[dx,height,du.health])
func _run():
	var stage=Node2D.new()
	stage.process_mode=Node.PROCESS_MODE_DISABLED
	root.add_child(stage)
	var controls=preload("res://controls_manager.gd").new()
	controls.settings_path="res://../evidence/controls-local.cfg"
	stage.add_child(controls)
	du=preload("res://combat/kui_duel.gd").new()
	du.setup(controls,preload("res://ui_v2/ui_theme.gd").create(),"res://../evidence/boundary-test.cfg")
	stage.add_child(du)
	# Sample dt=0 so gravity cannot move a test point across a strict edge.
	wave(28.9,0,0,"hit")
	wave(29.1,0,0,"safe")
	wave(-28.9,0,0,"hit")
	wave(-29.1,0,0,"safe")
	wave(0,53.99,0,"hit")
	wave(0,54,0,"safe")
	wave(0,54.01,0,"safe")
	wave(-24.1,0,0.4,"hit")
	wave(-24,0,0.4,"parry")
	wave(108,0,0.4,"parry")
	wave(108.1,0,0.4,"safe")
	wave(0,0,0.269,"hit")
	wave(0,0,0.27,"parry")
	wave(0,77.99,0.4,"parry")
	wave(0,78,0.4,"safe")
	bolt(-86,0,false)
	bolt(85.99,0,true)
	bolt(-85.99,170,true)
	bolt(86,170,false)
	bolt(0,170,true)
	for x in [400,450]:
		du._start()
		du.phase=2
		du.hero_pos.x=x
		du._set_beat("tell_bolt",1.25)
		var midpoint=(du.x_marks[0]+du.x_marks[1])*0.5
		check(absf(du.x_marks[0]-du.x_marks[1])==268,"double lightning spacing at x=%d"%x)
		du.hero_pos.x=midpoint
		du._set_beat("bolt",0.42)
		check(du.health==5,"center gap safe at x=%d"%x)
	print("BOUNDARIES checks=%d failures=%d"%[count,failed])
	stage.queue_free()
	await process_frame
	await process_frame
	quit(1 if failed else 0)
