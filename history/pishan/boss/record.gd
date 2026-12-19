extends SceneTree
# All physics ticks are advanced explicitly so the sampled beat and its first damaging tick agree.
const DT := 1.0/60.0
const Sink := preload("res://render_sink.gd")
var file: FileAccess
var fails := 0
var checks := 0
var events := {}
var controls
var stage
var want_draw := true

func _initialize():
	call_deferred("_run")

func test(ok, label):
	checks+=1
	if not ok:
		fails+=1
		push_error("FAIL "+label)
	else:
		print("PASS "+label)

func _run():
	want_draw=not "--logic" in OS.get_cmdline_user_args()
	stage=Node2D.new()
	stage.process_mode=Node.PROCESS_MODE_DISABLED
	root.add_child(stage)
	controls=preload("res://controls_manager.gd").new()
	controls.settings_path="res://../evidence/controls-local.cfg"
	stage.add_child(controls)
	if want_draw: backgrounds()
	for kind in ["melee","ranged","guardian"]:
		sample_pass(kind)
	for sword in [false,true]:
		sample_orb(sword)
	sample_boss()
	if want_draw:
		save_data("geometry",{"shapes":Sink.shapes})
	save_data("ticks",events)
	print("TRACE checks=%d failures=%d"%[checks,fails])
	stage.queue_free()
	await process_frame
	await process_frame
	quit(1 if fails else 0)

func save_data(id,data):
	var f=FileAccess.open("res://../evidence/"+id+".json",FileAccess.WRITE)
	f.store_string(JSON.stringify(data,"",false))
	f.close()

func backgrounds():
	var bg = {}
	var pass_bg = preload("res://tracing/pass_landscape.gd").new()
	pass_bg._draw()
	bg["pass"]=pass_bg.sink.out
	pass_bg.free()
	for sword in [false,true]:
		var trial = preload("res://tracing/trial_landscape.gd").new()
		trial.sword_room=sword
		trial._draw()
		bg["sword" if sword else "bow"]=trial.sink.out
		trial.free()
	var arena = preload("res://tracing/kui_arena.gd").new()
	for i in [1,2]:
		arena.sink.out=[]
		arena.paint(stage,3.5,i,0)
		bg["kui"+str(i)]=arena.sink.out
	save_data("scenes",bg)
	print("Paint sources=",bg.keys()," mesh groups=",Sink.shapes.size())

func begin(id):
	events[id]=[]
	file=FileAccess.open("res://../evidence/"+id+(".jsonl" if want_draw else "-logic.jsonl"),FileAccess.WRITE)

func frame_row(id,tick,d,evt):
	d.f=tick
	evt=evt.trim_prefix("|")
	d.event=evt
	if evt!="":
		events[id].append([tick,evt])
	file.store_line(JSON.stringify(d,"",false))

func end(id):
	file.close()
	print(id," ",events[id])

func hero_row(h,p,s):
	var sprite=h.sprite
	return [p.x,p.y,h.portrait[String(sprite.animation)][sprite.frame].file,sprite.position.x,sprite.position.y,s.x,s.y]

func sample_pass(kind):
	var room=preload("res://combat/encounters_v2/encounter.tscn").instantiate()
	room.auto_save=false
	room.controls_path="res://../evidence/controls-local.cfg"
	stage.add_child(room)
	room.state="fighting"
	room._spawn_wave(2 if kind=="guardian" else 1)
	var e=room.enemies[1 if kind=="ranged" else 0]
	var live=preload("res://tracing/pass_spirit.gd").new()
	var old=preload("res://tracing/old_pass_spirit.gd").new()
	var echo=preload("res://tracing/spirit_exit.gd").new()
	var player=room.player
	var fired=[]
	e.attack_requested.connect(func(k,o,t): fired.append([k,o,t]))
	var target=2 if kind=="guardian" else 1
	# Begin 54 ticks to the right of home, inside the patrol radius.
	# Use the spawn-contact guard to let ranged actors patrol before target acquisition.
	if kind!="melee":
		e.position.x+=e.move_speed*0.45*DT*54
		player.position.x=515 if kind=="ranged" else 586
		player.awaiting_spawn_contact=true
	var start_x=e.position.x
	var last_px=player.position.x
	var last=""
	var release=-1
	var warn=0
	var death=-1
	var hp=room.health
	var tx=0
	var hits=0
	var id=kind
	begin(id)
	# Separate pose fixture for noticing a target. The original game has no idle beat before engagement.
	e.state="idle"
	for i in range(440):
		var evt=""
		if i==18: e._enter("patrol")
		if kind=="melee":
			player.position.x=150.0+150.0*smoothstep(40.0,68.0,float(i))
		if i==72 and kind!="melee":
			test(start_x-e.position.x>38 and absf(e.position.x-e.home.x)<0.01,kind+" actual patrol cycle")
			player.awaiting_spawn_contact=false
		if death<0:
			if i>=18:
				room._tick_projectiles(DT)
				room.invulnerability=maxf(0,room.invulnerability-DT)
				e._physics_process(DT)
			else:
				e.state_time+=DT
			if last!=e.state:
				evt=e.state
				if e.state=="windup":
					warn=i
					evt="tell_"+e.attack_kind
					tx=e.locked_target.x
				if e.state=="recover":
					release=i
					evt="release_"+e.attack_kind
					test(absf(i-warn-ceil(e.warning_duration*60))<=1,kind+" release frame "+str(i-warn))
					test(fired[-1][2].x==tx,kind+" lock")
				last=e.state
			if e.state=="windup" and i==warn+19:
				e.hit(1)
				evt="hurt"
				hits+=1
			if e.state=="recover" and fired.size()==target and i==release+39+(40 if kind=="ranged" else 0):
				death=i
			if (kind=="ranged" and release>=0 and i==release+79):
				death=i
			if death==i:
				echo.pieces=live.last_parts.duplicate()
				echo.facing=live.last_facing
				e.hit(e.health)
				evt="dead"
				test(not e.attack_enabled and e.health<=0,kind+" exit cancels combat")
		if hp!=room.health:
			evt+="|damage"
			hp=room.health
		player.hero_rig.update_motion(true,(player.position.x-last_px)/DT,0,false,DT)
		last_px=player.position.x
		var d={"state":e.state,"at":e.state_time,"move":e.attack_kind,"hp":e.health,"heroHp":room.health,"player":hero_row(player.hero_rig,player.position,player.visual.scale),"x":e.position.x,"y":e.position.y,"lock":tx,"warn":e.warning_duration,"shots":[],"hurt":e._hurt_time,"stride":e.stride_phase}
		if e.attack_kind in ["slash","slam"]:
			var area=e.warning_rect()
			d.box=[area.position.x,area.position.y,area.size.x,area.size.y]
		for shot in room.projectiles: d.shots.append([shot.node.position.x,shot.node.position.y])
		if death<0:
			live.sink.out=[]
			live.show_fx=false
			live.paint(e)
			d.tip=[e.position.x+live.impact_tip.x*live.last_facing,e.position.y+live.impact_tip.y]
			if i==release:
				if e.attack_kind=="slash":
					test(absf(d.tip[0]-d.box[0])<0.01 and d.tip[1]==554,kind+" tip "+str(d.tip))
				elif e.attack_kind=="slam":
					test(absf(d.tip[1]-590)<0.01,kind+" fist "+str(d.tip))
				else:
					test(Vector2(d.tip[0],d.tip[1]).distance_to(e.locked_origin)<0.01,kind+" muzzle "+str(d.tip))
			if want_draw:
				d.draw=live.sink.out
				live.sink.out=[]
				live.show_fx=true
				live.paint(e)
				d.fx=live.sink.out
				old.sink.out=[]
				old.paint(e)
				d.old=old.sink.out
		elif want_draw:
			echo.age=(i-death)*DT
			echo.sink.out=[]
			if echo.age<echo.LIFETIME: echo._draw()
			d.draw=echo.sink.out
			d.old=[]
		frame_row(id,i,d,evt)
		if death>=0 and i-death>=28: break
	test(fired.size()>=target and death>=0,kind+" all attacks + exit")
	test(hits>=target,kind+" interrupted reaction")
	end(id)
	echo.free()
	room.queue_free()

func sample_orb(sword):
	var id="sword" if sword else "bow"
	var room = preload("res://combat/sword_encounter.gd").new() if sword else preload("res://combat/trial_controller.gd").new()
	stage.add_child(room)
	var player=preload("res://sword/sword_player_adapter.gd").new()
	room.add_child(player)
	player.position=Vector2(312,653)
	room.player=player
	room.active=true
	room.visible=true
	room._start_trial_round()
	var live=preload("res://tracing/trial_orb.gd").new()
	var old=preload("res://tracing/old_trial_orb.gd").new()
	room.guardian.add_child(live)
	room.guardian.add_child(old)
	var hp=room.health
	var shot_count=0
	begin(id)
	var debris=preload("res://tracing/orb_exit.gd").new()
	debris.sword=sword
	for i in 140:
		var evt="tell_orb" if i==0 else ""
		var prev=room.attack_phase
		room._physics_process(DT)
		if i==22:
			room.guardian.hit(1)
			evt="hurt"
		if i==112:
			room.guardian.hit(4)
			evt="dead"
			test(room.trial_won and room._enemy_projectiles.is_empty(),id+" exit clears fire")
		if prev>room.attack_phase and not room.trial_won:
			evt="release_orb"
			shot_count+=1
			var p=room._enemy_projectiles[-1].node.position
			test(absf((p.x+430*DT)-(room.guardian.position.x-55))<0.01 and p.y==622,id+" shot starts on iris")
		if hp!=room.health:
			evt+="|damage"
			hp=room.health
		player.hero_rig.update_motion(true,0,0,false,DT)
		var d={"state":"dead" if room.trial_won else "windup","move":"orb","at":room.attack_phase,"warn":room.TELEGRAPH_SECONDS,"x":room.guardian.position.x,"y":610,"hp":room.guardian.health,"heroHp":hp,"player":hero_row(player.hero_rig,player.position,player.visual.scale),"shots":[]}
		for shot in room._enemy_projectiles: d.shots.append([shot.node.position.x,shot.node.position.y])
		if not room.trial_won:
			live._process(DT)
			var tip=room.guardian.position+live.iris_tip(1.0)
			d.tip=[tip.x,tip.y]
			if evt=="release_orb":
				test(live.iris_tip(-1.0)==Vector2(-55,12) and live.iris_tip(1.0)==Vector2(-55,12),id+" both bronze tips aligned on release")
		if want_draw and room.trial_won:
			debris.sink.out=[]
			debris.age=(i-112)*DT
			if debris.age<debris.LIFE: debris._draw()
			d.draw=debris.sink.out
			d.old=[]
		elif want_draw:
			old._process(DT)
			live.show_fx=false
			live.sink.out=[]
			live._draw()
			d.draw=live.sink.out
			live.show_fx=true
			live.sink.out=[]
			live._draw()
			d.fx=live.sink.out
			old.sink.out=[]
			old._draw()
			d.old=old.sink.out
		frame_row(id,i,d,evt)
	test(shot_count==2,id+" two shots")
	debris.free()
	end(id)
	room.queue_free()


func sample_boss():
	var id="kui"
	var arena=preload("res://combat/kui_duel.gd").new()
	arena.setup(controls,preload("res://ui_v2/ui_theme.gd").create(),"res://../evidence/kui-test.cfg")
	stage.add_child(arena)
	var live=preload("res://tracing/kui_spirit.gd").new()
	var old=preload("res://tracing/old_kui_spirit.gd").new()
	begin(id)
	arena._start()
	var last=""
	var hp=arena.health
	var score=arena.strength
	var parry=0
	var wave_count=0
	var bolts=0
	var tags=[]
	var last_hit=-1
	var min_clearance=1000.0
	for i in 2600:
		var evt=""
		var dir=0
		if arena.beat=="tell_bolt" and arena.duration-arena.timer>0.32:
			var mark=arena.x_marks[0]
			if absf(arena.hero_pos.x-mark)<130: dir=1 if mark<413 else -1
		for a in ["move_left","move_right","shoot"]: Input.action_release(a)
		if dir!=0: Input.action_press("move_right" if dir>0 else "move_left")
		if arena.beat=="open" and (arena.phase==1 or wave_count>=3):
			Input.action_press("shoot")
		if arena.beat=="wave" and not arena.wave_done:
			if wave_count==2 and arena.wave_x<arena.hero_pos.x+115: arena._queued_swing=true
			if wave_count>=3 and arena.wave_x<arena.hero_pos.x+280: arena._queued_jump=0.14
		arena._physics_process(DT)
		var state=arena.beat if arena.mode=="fight" else arena.mode
		if state!=last:
			evt=state
			last=state
			if state=="wave": wave_count+=1
			if state=="bolt":
				bolts+=1
				test(arena.x_marks.size()==arena.phase,"strike count phase "+str(arena.phase))
			tags.append(str(arena.phase)+state)
		if hp!=arena.health:
			hp=arena.health
			evt+="|damage"
		if parry!=arena.parries:
			parry=arena.parries
			evt+="|parry"
		if score!=arena.strength:
			score=arena.strength
			evt+="|core"
			last_hit=i
		var d={"state":state,"phase":arena.phase,"at":arena.duration-arena.timer,"warn":arena.duration,"hp":arena.strength,"heroHp":arena.health,"x":arena.core.x,"y":arena.core.y,"marks":Array(arena.x_marks),"wave":arena.wave_x,"gone":arena.wave_done,"player":hero_row(arena.hero,arena.hero_pos,arena._base.scale),"shots":[],"swing":arena.swing,"hurt":arena.stagger,"defeat":arena.defeat}
		for shot in arena.bolts:
			d.shots.append([shot.from.x,shot.from.y,shot.time,shot.power])
		live.beat=arena.beat
		live.beat_age=arena.duration-arena.timer
		live.floor_y=arena.FLOOR_Y
		live.sink.out=[]
		live.show_fx=false
		live.paint(arena,arena.core,arena.clock,arena.phase,arena.charge(),arena.stagger,arena.defeat)
		d.hoof=live.hoof_y
		d.head=[live.head_delta.x,live.head_delta.y]
		if state=="wave" and evt=="wave": test(absf(live.hoof_y-552)<0.01,"hoof reaches court at release")
		if state=="fight" or arena.mode=="fight":
			min_clearance=minf(min_clearance,arena.core.x+live.head_delta.x-164.0-742.0)
		if want_draw:
			d.draw=live.sink.out
			old.sink.out=[]
			old.paint(arena,arena.core,arena.clock,arena.phase,arena.charge(),arena.stagger,arena.defeat)
			d.old=old.sink.out
		frame_row(id,i,d,evt.trim_prefix("|"))
		if arena.mode in ["won","lost"]: break
	for a in ["move_left","move_right","shoot"]: Input.action_release(a)
	for key in ["1wave","1bolt","2rage","2wave","2bolt","2finish","2won"]: test(key in tags,"boss state "+key)
	test(parry>0,"real parry")
	test(hp<5 and hp>0,"observed damage + survival")
	test(arena.strength==0 and last_hit>0,"zero strength reached by gated shots")
	test(min_clearance>45,"clearance to max player pivot %.2f"%min_clearance)
	end(id)
	arena.free()
