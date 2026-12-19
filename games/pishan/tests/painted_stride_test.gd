extends SceneTree
## Exercise the production renderer with deterministic post-move samples.
## Use the real hero and weapon nodes. Do not write a save or use a clock.
const Player = preload("res://player.gd")
const DISTANCE := 342.0 * 0.8 * 72.0 / 410.0
var errors := 0
var samples := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok:bool, why:String) -> void:
	if ok: return
	errors += 1
	if errors<8: printerr("FAIL: ",why)

func _run() -> void:
	var hero := CharacterBody2D.new()
	hero.set_script(Player)
	root.add_child(hero)
	hero.set_physics_process(false)
	var rig = hero.hero_rig
	var ink = rig.ink
	var axe = hero.weapons_v2._axe_visual
	var cache := {}
	var signs := {}
	var max_shoe_error := 0.0
	# Scan the two support intervals, including the wrap at the left seam.
	# Measure on the support side of the drawing, not just on the lower foot.
	# During leg crossing both feet can share a row, so sample each mark's
	# own cel once here and check the held-cel correction between marks below.
	for direction in [-1,1]:
		hero.visual.scale.x = -direction*rig.WORLD_SCALE
		rig.reset_motion()
		hero.can_axe = false
		rig.update_motion(true,direction*84.0,0.0,false,1.0/60)
		check(axe.grip_segment().is_empty(),"no axe before forging")
		hero.can_axe = true
		var hits := {}
		for n in range(342):
			var dist := float(n) + 0.1
			ink.painted_phase = dist/342.0
			ink.sync_pose()
			var j:int = ink.sample
			check(ink.painting=="stride" and j in range(33),"wrong walk clip")
			if j not in range(33): continue
			var name := "stride_%d.png" % j
			check(ink.visible and ink.texture.resource_path.ends_with(name) and rig.sprite.self_modulate.a==0.0,"duplicate or missing body")
			var shaft:PackedVector2Array = axe.grip_segment()
			check(shaft.size()==3,"missing axe on "+name)
			if shaft.size()==3:
				var grip:Vector2 = ink.to_local(axe.to_global(shaft[1]))-ink.offset
				check(grip.x>238.0 and grip.x<281.0 and grip.y>=205.0 and grip.y<250.0,"haft detached")
				if not cache.has(j):
					var raster:Image = ink.texture.get_image()
					check(raster.has_mipmaps() and raster.get_size()==Vector2i(512,512),"walk texture format")
					check(raster.get_pixel(int(grip.x),int(grip.y)).a>0.9,"haft through air")
					cache[j] = true
			var mark:float = ink.WALK_MARKS[j]
			if j==0 and dist>171.0: mark=342.0
			var root := Vector2(direction*dist*0.8*rig.WORLD_SCALE,0.0)
			var pin:Vector2 = root + ink.to_global(ink.offset+Vector2(214+mark*0.8,480))
			var expected:Vector2 = Vector2(direction*(256.0+ink._walk_lean-214.0)*rig.WORLD_SCALE,0)
			max_shoe_error = maxf(max_shoe_error,pin.distance_to(expected))
			check(absf(dist-mark)<9.1,"non-nearest cel or loop jump")
			hits[j] = true
			samples += 1
		check(hits.size()==33,"incomplete cycle")
		signs[direction] = hits.size()
		for rate in [30,60,120]:
			rig.reset_motion()
			for step in range(rate):
				rig.update_motion(true,direction*84.0,0.0,false,1.0/rate)
			check(ink.painting=="stride" and absf(ink.painted_phase-fposmod(84.0/DISTANCE,1.0))<0.0001,"frame-rate dependence")
			rig.update_motion(true,direction*390.0,0.0,false,1.0/rate)
			check(ink.painting=="sprint" and not axe.grip_segment().is_empty(),"run transition")
			rig.update_motion(true,direction*133.0,0.0,false,1.0/rate)
			check(ink.painting=="stride","return to half stick")
			rig.update_motion(true,0,0,false,1.0/rate)
			check(ink.painting=="rest" and ink.offset==-ink.CONTACT,"stop must clear correction")
			rig.set_bow_pose(Vector2.RIGHT,0.8,true,false)
			check(axe.grip_segment().is_empty() and ink.painting=="bow","bow and axe overlap")
			rig.set_bow_pose(Vector2.RIGHT,0.0,false,false)
			# The same thumb position must select the same gait up and down.
			# The actual slope distance, not stick displacement, advances the feet.
			for path_speed in [160.36,163.10]:
				rig.reset_motion()
				for step in range(rate):
					rig.update_motion(true,direction*159.079,0.0,false,1.0/rate,&"",path_speed/rate)
					check(ink.painting=="stride","slope changed the steady 55% gait")
				check(absf(ink.painted_phase-fposmod(path_speed/DISTANCE,1.0))<0.0001,"grade distance lost")
			for speed in [162.1,159.0,142.1,141.9,155.0]:
				rig.update_motion(true,direction*speed,0.0,false,1.0/rate)
				check(ink.painting==("stride" if speed in [141.9,155.0] else "sprint"),"walk/run hysteresis")
	check(max_shoe_error<0.001,"held cel registration")
	hero.queue_free()
	await process_frame
	print("PAINTED_STRIDE samples=%d poses=%s covered=%d math_error=%.6f errors=%d" % [samples,signs,cache.size(),max_shoe_error,errors])
	quit(1 if errors else 0)
