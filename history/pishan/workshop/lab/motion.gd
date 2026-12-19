extends SceneTree
## Use the live input map, motor, recovery, automatic edge crossing and camera.
## Only reset between named fixtures. A 60 Hz trace accompanies each 20 fps reel.
const HOST := preload("res://lab/host.gd")
const VIEW := preload("res://maps/lotus/cave_view.gd")
var lab := HOST.new()
var h
var log_file: FileAccess
var out: String
var frame := 0
var errors := 0
var show_pixels := false
var route := ""
var tag := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.add_child(lab)
	show_pixels = DisplayServer.get_name()!="headless"
	tag = str(root.size.x) if show_pixels else "无头"
	out = ProjectSettings.globalize_path("res://../运行记录/1218/P20/连续/").simplify_path() + "/"
	DirAccess.make_dir_recursive_absolute(out+tag)
	log_file = FileAccess.open(out+tag+".csv",FileAccess.WRITE)
	log_file.store_line("片段,物理帧,取景帧,室ID,脚X,脚Y,站面,垂直下方实台,水平速度,垂直速度,朝向,远层X,近层X,换室计时,输入横轴,起跳,事件")
	h = lab.cave("fern",false)
	h.set_physics_process(false)
	_begin("A","fern",Vector2(1030,536))
	for step in 84:
		await _step(1 if step<71 else 0)
	_check(h.room=="brook" and h.motor.floor_id==0,"fern -> brook")
	h.flags = {"bow":true,"axe":true,"soul":true,"won":false}
	h.goal = "summit"
	_begin("B","pool",Vector2(226,536))
	h.opened.append(HOST.GRAPH.between("pool","lotus"))
	for step in 87:
		await _step(-1 if step<76 else 0)
	_check(h.room=="lotus" and h.motor.floor_id==4,"pool -> lotus")
	_begin("C","bridge",Vector2(943,458))
	var first := false
	for step in 120:
		var dest := 1164 if step<63 else 918
		await _step(_axis(dest),step in [0,63])
		if h.motor.floor_id==4: first = true
	_check(first and h.motor.floor_id==3,"bridge -> right bank -> bridge")
	_begin("D","fire",Vector2(772,177))
	h.motor.velocity.y = 15
	var bank := false
	for step in 105:
		await _step(_axis(883 if step<44 else 590),step==44)
		if h.motor.floor_id==2: bank = true
	_check(bank and h.motor.floor_id==1,"fire high -> right ledge -> center")
	_begin("E","fire",Vector2(744,372))
	h.motor.velocity.y = 90
	for step in 63: await _step(_axis(888),step==1)
	_check(h.motor.floor_id==2,"fire low + jump -> right ledge")
	_begin("F","fire",Vector2(744,372))
	h.motor.velocity.y = 90
	var recovery := false
	for step in 78:
		await _step(0)
		if h.motor.floor_id==1 and h.motor.pos.x<700: recovery=true
	_check(recovery,"fire straight drop -> safe floor")
	_begin("G","fern",Vector2(243,536))
	var root_landing := false
	for step in 99:
		await _step(_axis(271),step in [0,18])
		if h.motor.floor_id==3: root_landing=true
	_check(root_landing,"double jump to root bridge")
	log_file.close()
	h.set_physics_process(false)
	h.music.set_process(false)
	for channel in h.music.get_children():
		channel.stop()
		channel.stream = null
	lab.queue_free()
	# Let the Dummy audio mix release the last buffers in accelerated runs.
	var deadline := Time.get_ticks_msec()+140
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if not show_pixels: OS.delay_msec(4)
	print("MOTION ",tag," steps=",frame," frames=",frame/3," failures=",errors)
	if errors == 0: print("RENDER_OK" if show_pixels else "MOTION_OK")
	quit(0 if errors==0 else 1)

func _axis(target:int) -> int:
	var dx := target - float(h.motor.pos.x)
	return int(signf(dx)) if absf(dx)>17 else 0

func _begin(label:String,place:String,point:Vector2) -> void:
	route = label
	h._enter(place,Vector2i.ZERO)
	h.mode = "travel"
	h.warp = 0.0
	h.time = 1.0
	h.intro = 0.0
	h.fade = 0.0
	h.invulnerable = 0
	h.blocked = 0.0
	h.motor.reset(point,h.ground,false)
	h.motor.facing = -1 if label=="B" else 1
	# Only the bridge's two enemies are removed to isolate the sign and landing.
	if place=="bridge":
		for enemy in h.foes: enemy.gone = true
	h._update_pose(0.0)

func _step(axis:int,jump := false) -> void:
	for a in ["move_left","move_right"]:
		if Input.is_action_pressed(a): Input.action_release(a)
	if axis!=0: Input.action_press("move_left" if axis<0 else "move_right")
	h._actions.jump = jump
	h._physics_process(1.0/60.0)
	var below := VIEW._below(h.ground,h.motor.pos,h.motor.jump_lock)
	var pic_id := floori(frame/3.0) if frame%3==0 else -1
	if below>=0:
		var table: Array = h.ground[below]
		if h.motor.pos.x<table[0] or h.motor.pos.x>table[0]+table[2]: errors+=1
	log_file.store_csv_line([route,str(frame),str(pic_id),h.room,str(h.motor.pos.x),str(h.motor.pos.y),str(h.motor.floor_id),str(below),str(h.motor.velocity.x),str(h.motor.velocity.y),str(h.motor.facing),str(h.scenery._rock.position.x),str(h.scenery._bank.position.x),str(h.warp),str(axis),str(jump),h.motor.event])
	if show_pixels and pic_id>=0:
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image.save_jpg(out+tag+"/%04d.jpg"%pic_id,0.94)!=OK: errors+=1
	frame+=1

func _check(good: bool, goal: String) -> void:
	if not good: errors+=1
	print("PASS " if good else "FAIL ",route," ",goal," end=",h.room," ",h.motor.pos," floor=",h.motor.floor_id)


