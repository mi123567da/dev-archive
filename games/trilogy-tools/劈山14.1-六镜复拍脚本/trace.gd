extends SceneTree
# Camera, scene graph, rendering, movement and combat are those of the target pack.
# No camera movements or scene edits within shots. Event injection stays in Godot.
var out:String
var game
var p
var cave
var file:FileAccess
var actions:FileAccess
var f:=0
var shot:=""
var last_arrow
var shots:=0
var dry:=false
var bad:=false
var last_tick:=-1
var probe:=false
var pressed:Dictionary={}
func _initialize()->void:
	run.call_deferred()

func key(code:Key,down:bool)->void:
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.physical_keycode=code
	ev.pressed=down
	ev.echo=false
	if down:pressed[code]=true
	else:pressed.erase(code)
	ev.shift_pressed=pressed.has(KEY_SHIFT)
	ev.ctrl_pressed=pressed.has(KEY_CTRL)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	actions.store_csv_line(PackedStringArray([f,shot,OS.get_keycode_string(code),down,"","",Engine.get_physics_frames()]))

func mouse(at:Vector2,button:=false,down:=false)->void:
	var ev:InputEventMouse
	if button:
		ev=InputEventMouseButton.new()
		ev.button_index=MOUSE_BUTTON_RIGHT
		ev.pressed=down
	else:ev=InputEventMouseMotion.new()
	ev.position=root.get_final_transform()*at
	ev.global_position=ev.position
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	actions.store_csv_line(PackedStringArray([f,shot,"RMB" if button else "pointer",down,ev.position.x,ev.position.y,Engine.get_physics_frames()]))

func emitted(b)->void:
	shots+=1
	last_arrow=b
	print("ARROW ",f," ",b.charge," ",b.velocity," ",b.arrow_gravity)

func mark(name_:String)->void:
	# Begin input just after a completed frame, even on shots starting with movement.
	if not dry:await RenderingServer.frame_post_draw
	shot=name_
	last_tick=-1
	print("CUT ",shot," ",f)
	actions.store_csv_line(PackedStringArray([f,shot,"CUT","","","",Engine.get_physics_frames()]))

func sample(tag:String,count:int)->void:
	for i in count:
		if dry:await process_frame
		else:await RenderingServer.frame_post_draw
		var tick:=Engine.get_physics_frames()
		if last_tick!=-1 and tick!=last_tick+1:
			bad=true
			print("GAP ",f," ",tick-last_tick)
		last_tick=tick
		var m=p if cave==null else cave.motor
		var a:Node2D=p if cave==null else cave.hero_root
		var h=p.hero_rig if cave==null else cave.hero
		var ink=h.ink
		var pos:Vector2=p.global_position if cave==null else m.pos
		var center:Vector2=a.get_global_transform_with_canvas().origin*Vector2(1280,720)/root.get_visible_rect().size
		var fg:=int(signf(-h.get_global_transform_with_canvas().x.x))
		var sb=p.get_node_or_null("SwordBodyExternalArt") if cave==null else null
		var sword:bool=sb!=null and sb.is_visible_in_tree()
		var visible:String=sb.texture.resource_path if sword else (ink.texture.resource_path if ink.visible and ink.texture else "")
		var bullet:bool=cave==null and is_instance_valid(last_arrow) and last_arrow.is_inside_tree() and not last_arrow.is_queued_for_deletion()
		var coords:Vector2=last_arrow.global_position if bullet else Vector2.ZERO
		var v:Vector2=last_arrow.velocity if bullet else Vector2.ZERO
		var deck=game.map.standing_body() if cave==null else null
		var grip:int=-1 if cave!=null else p.weapons_v2._axe_visual.grip_segment().size()
		var back:bool=false
		if grip==3:
			var points=p.weapons_v2._axe_visual.grip_segment()
			var shaft:Vector2=points[2]-points[1]
			back=shaft.x*p.facing<0.0 and shaft.y<0.0
		var row:=[f,tick,Engine.get_process_frames(),shot,tag,i,pos.x,pos.y,m.velocity.x,m.velocity.y,center.x,center.y,m.facing,fg,m.floor_id>=0 if cave!=null else p.is_on_floor(),h.motion_state,h.sprite.animation,ink.painting,ink.sample,visible,ink.rotation,ink.stoop,Input.get_axis("move_left","move_right"),Input.is_action_pressed("crouch"),p._wall_direction,p._wall_control_lock,p.archery.drawing,p.archery.charge,shots,bullet,coords.x,coords.y,v.x,v.y,last_arrow.charge if bullet else 0,last_arrow.arrow_gravity if bullet else 0,m.event if cave!=null else "",m.tether if cave!=null else -1,m.swing if cave!=null else p._sword_flash,ink.carry_arc,game.map.recoveries,p._map_walk_held(),grip,game.page,game.map.camera.zoom.x if cave==null else 0,deck.name if deck!=null else "",ink.painted_phase, int(p._wall_cling_time*10000),back]
		file.store_csv_line(PackedStringArray(row))
		if i==0 and count>1:print(f," ",shot," ",tag," ",pos," ",ink.painting," ",center)
		if not dry and (not probe or (i==0 and count>1) or f%30==0):
			var im:=root.get_texture().get_image()
			if im.get_size()!=Vector2i(1280,720) or im.save_jpg(out.path_join("frames/%05d.jpg"%f),0.993)!=OK:
				print("CAPTURE_FAILED ",f)
				bad=true
		f+=1
	file.flush()
	actions.flush()

func wait_frames(n:int)->void:
	for i in n:await process_frame

func check(ok:bool,what:String)->void:
	if not ok:
		print("FAIL ",f," ",what)
		bad=true

func checkpoint(loc:String,gear:bool,part:String)->void:
	check(pressed.is_empty(),"input clear before checkpoint")
	shot=part+"_prep"
	if is_instance_valid(game):
		await game.prepare_exit()
		game.queue_free()
		await wait_frames(5)
	last_arrow=null
	var save=load("res://maps/painted_save.gd")
	var carry:bool=gear and part!="lotus"
	var config={"progress":{"has_bow":gear,"has_axe":carry,"has_soul":false,"won":false},"checkpoints":{"mountain":loc,"underworld":"underworld_portal"},"active_region":"mountain","world_state":{}}
	var path="user://take141_"+part+".json"
	check(save.write_save(config,path) and save.read_save(path).ok,"save")
	game=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.save_path=path
	root.add_child(game)
	await wait_frames(35)
	check(root.gui_get_focus_owner()!=null and root.gui_get_focus_owner().text=="继续旅程","continue focus")
	key(KEY_ENTER,true)
	await wait_frames(2)
	key(KEY_ENTER,false)
	await wait_frames(63)
	p=game.map.player
	p.bullet_fired.connect(emitted)
	check(game.page=="game" and p.is_on_floor() and p.global_position.distance_to(game.map.landmark_position(loc))<2 and game.map.has_axe==carry and game.map.has_bow==gear and game.map.checkpoint_keys.mountain==loc,"checkpoint "+loc)
	print("CONTINUE ",part," ",loc," ",p.global_position," bow=",gear," axe=",carry," frame=",f)

func trail()->void:
	await checkpoint("spawn",false,"trail")
	await mark("trail")
	await sample("intro",7)
	key(KEY_C,true)
	key(KEY_D,true)
	await sample("soft",124)
	key(KEY_C,false)
	await sample("stride_out",83)
	key(KEY_C,true)
	await sample("soft_again",42)
	key(KEY_C,false)
	key(KEY_D,false)
	await sample("stop",11)

func altar()->void:
	await checkpoint("bow",true,"altar")
	key(KEY_A,true)
	await wait_frames(84)
	key(KEY_A,false)
	await wait_frames(26)
	await mark("altar")
	key(KEY_C,true)
	key(KEY_D,true)
	await sample("axe_climb",150)
	key(KEY_C,false)
	await sample("axe_run",59)
	key(KEY_D,false)
	await sample("altar_hold",16)
	key(KEY_D,true)
	key(KEY_SPACE,true)
	await sample("launch",2)
	key(KEY_SPACE,false)
	await sample("fly",29)
	key(KEY_D,false)
	key(KEY_S,true)
	await sample("air_brake",17)
	key(KEY_S,false)
	await sample("arrival",38)

func low()->void:
	await checkpoint("spawn",false,"low")
	key(KEY_D,true)
	await wait_frames(103)
	await mark("low")
	await sample("approach",66)
	key(KEY_SHIFT,true)
	await sample("crouch_in",12)
	await sample("creep",128)
	key(KEY_SHIFT,false)
	await sample("rise",14)
	await sample("climb",74)
	key(KEY_D,false)
	await sample("plant",18)

func wall()->void:
	await checkpoint("spawn",false,"cliff")
	key(KEY_A,true)
	for i in 360:
		await process_frame
		if p.global_position.x<578.0*game.map.map_scale:break
	await mark("cliff")
	await sample("approach",39)
	key(KEY_A,false)
	await sample("pause",9)
	for i in 3:
		key(KEY_S,true)
		key(KEY_SPACE,true)
		await sample("drop",2)
		key(KEY_SPACE,false)
		key(KEY_S,false)
		for j in 25:
			await sample("sink",1)
			if p.is_on_floor() or p.global_position.y>490.0*game.map.map_scale:break
		print("DESCENT ",p.global_position/game.map.map_scale," ",game.map.standing_body())
		if not p.is_on_floor():break
	key(KEY_A,true)
	for i in 48:
		await sample("in",1)
		if p._wall_cling_time>0:break
	print("WALL ",p.global_position/game.map.map_scale," ",p._wall_cling_time)
	await sample("on_wall",7)
	key(KEY_A,false)
	key(KEY_SPACE,true)
	await sample("push",3)
	key(KEY_SPACE,false)
	await sample("turn",10)
	key(KEY_D,true)
	await sample("out",20)
	key(KEY_D,false)

func arrows()->void:
	await checkpoint("summit",true,"bow")
	await mark("bow")
	await sample("start",11)
	key(KEY_D,true)
	await sample("step",20)
	key(KEY_D,false)
	await sample("brace",22)
	var origin:Vector2=p.archery.get_global_transform_with_canvas()*p.archery.origin
	var at:=origin+Vector2(526,-18)
	mouse(at)
	mouse(at,true,true)
	await sample("draw_full",60)
	mouse(at,true,false)
	await sample("long_arrow",42)
	mouse(at)
	mouse(at,true,true)
	await sample("quick",5)
	mouse(at,true,false)
	await sample("short_arrow",43)
	var high:=origin+Vector2(406,-306)
	mouse(high)
	mouse(high,true,true)
	await sample("raise",30)
	mouse(high,true,false)
	await sample("sky",9)
	var second:=origin+Vector2(470,-155)
	mouse(second)
	mouse(second,true,true)
	await sample("redraw",12)
	mouse(second,true,false)
	await sample("finish_shot",34)

func lotus()->void:
	await checkpoint("spawn",true,"lotus")
	key(KEY_L,true)
	await wait_frames(2)
	key(KEY_L,false)
	check(game.page=="lotus" and is_instance_valid(game._cave),"L lotus")
	cave=game._cave
	for i in 208:await process_frame
	await mark("lotus")
	await sample("gate",14)
	key(KEY_D,true)
	await sample("run",14)
	key(KEY_D,false)
	await sample("plant",7)
	key(KEY_K,true)
	await sample("swing",2)
	key(KEY_K,false)
	await sample("follow",3)
	key(KEY_E,true)
	await sample("tether",2)
	key(KEY_E,false)
	key(KEY_D,true)
	await sample("swing_up",30)
	key(KEY_D,false)
	await sample("touch",26)
	key(KEY_D,true)
	await sample("step",2)
	key(KEY_E,true)
	await sample("second",2)
	key(KEY_D,false)
	key(KEY_E,false)
	await sample("leap",55)
	key(KEY_A,true)
	await sample("back",42)
	key(KEY_A,false)
	await sample("end",35)

func run()->void:
	var args:=OS.get_cmdline_user_args()
	out=args[0].replace("\\","/")
	dry="--dry" in args
	probe="--probe" in args
	var app:=OS.get_environment("APPDATA").replace("\\","/")
	print("userdir=",OS.get_user_data_dir()," app=",app)
	if app!=out+"/APPDATA" or not OS.get_user_data_dir().replace("\\","/").begins_with(app+"/") or Engine.physics_ticks_per_second!=60:
		quit(3)
		return
	seed(808)
	file=FileAccess.open(out.path_join("trace.csv"),FileAccess.WRITE)
	file.store_line("f,tick,draw,shot,tag,i,x,y,vx,vy,cx,cy,facing,look,ground,motion,clip,paint,frame,texture,rotation,stoop,axis,shift,wall,lock,drawing,charge,shots,bullet,bx,by,bvx,bvy,q,g,event,ring,swing,arc,rescues,slow,grip,page,zoom,support,phase,cling,back")
	actions=FileAccess.open(out.path_join("events.csv"),FileAccess.WRITE)
	actions.store_line("frame,shot,input,down,x,y,tick")
	await trail()
	await altar()
	await arrows()
	await wall()
	await low()
	await lotus()
	file.close()
	actions.close()
	print("TRACE_DONE frames=",f," arrows=",shots," bad=",bad)
	await game.prepare_exit()
	game.queue_free()
	for i in 5:await process_frame
	quit(2 if bad or not pressed.is_empty() else 0)
