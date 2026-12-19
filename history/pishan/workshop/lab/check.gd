extends SceneTree
const HOST := preload("res://lab/host.gd")
const MOTOR := preload("res://maps/lotus/lotus_motor.gd")
const VIEW := preload("res://maps/lotus/cave_view.gd")
const ARCH := preload("res://maps/lotus/fern_shapes.gd")
const EMBLEM := preload("res://maps/lotus/sigils.gd")
const GRAPH := HOST.GRAPH
const OUT := "res://../运行记录/1218/"
var checks := 0
var failed := 0
var lab := HOST.new()
var h
var summary := {}

func _initialize() -> void:
	call_deferred("_run")

func ok(condition: bool, context: String) -> void:
	checks += 1
	if not condition:
		printerr("FAIL ",context)
		failed += 1

func file(relative: String, read := false) -> FileAccess:
	return FileAccess.open(ProjectSettings.globalize_path(OUT+relative).simplify_path(),FileAccess.READ if read else FileAccess.WRITE)

func _run() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.add_child(lab)
	ok(OS.get_user_data_dir().replace("\\","/").begins_with(ProjectSettings.globalize_path("res://../隔离/").simplify_path()),"isolated data")
	h = lab.cave("fern")
	h.set_physics_process(false)
	var zeros := {"jump":false,"down":false,"shoot":false,"dash":false,"attack":false,"axe":false,"float_held":false}
	var n := 0
	var old_count := 0
	var gates := 0
	var ground_count := 0
	var logbook := file("P06/旧图脚点.csv")
	logbook.store_line("室ID,入室来源,脚X,脚Y,实际站面,净距")
	var layers := file("P20/图层实测.csv")
	layers.store_line("室ID,远层,中层,雾层,近层,远层位移,近层位移,远层最窄横余量,远层最窄纵余量")
	for key: String in GRAPH.ROOMS:
		h._enter(key,Vector2i.ZERO)
		for i in h.ground.size():
			var a: Array = h.ground[i]
			var x := (maxf(a[0],0)+minf(a[0]+a[2],1280))/2
			ok(MOTOR.floor_at(Vector2(x,a[1]),h.ground)==i,"solid top "+key+str(i))
			ground_count += 1
		ok(h.hero_root.get_index()>h.painted.get_index() and h.hero_root.get_index()>h._fixtures.get_index(),"actor order "+key)
		if h.stage.has("gate"):
			var gate: Vector2 = h.point("gate")
			ok(h.near_gate() and h.motor.floor_id>=0,"gate "+key)
			h.motor.pos.x += 76
			ok(not h.near_gate(),"interaction limit "+key)
			gates += 1
		for d: Vector2i in GRAPH.ends(key):
			h._enter(key,d)
			var p: Vector2 = h.motor.pos
			var j: int = h.motor.floor_id
			ok(j>=0,"%s %s entry" % [key,d])
			var a: Array = h.ground[j]
			var margin := minf(p.x-a[0],a[0]+a[2]-p.x)
			logbook.store_csv_line([key,h.portals[d].key,str(p.x),str(p.y),str(j),str(margin)])
			old_count += 1
		var layers_node = h.scenery
		var far = layers_node._rock
		var bank = layers_node._bank
		layers_node.follow(1.0,0,0)
		var oldx: Vector2 = Vector2(far.position.x,bank.position.x)
		layers_node.follow(1.0,1280,0)
		var motion := oldx-Vector2(far.position.x,bank.position.x)
		var boundary: Vector2 = far.position+far.texture.get_size()*far.scale-Vector2(1280,720)
		var near_end: Vector2 = bank.position+bank.texture.get_size()*bank.scale-Vector2(1280,720)
		ok(motion.is_equal_approx(Vector2(9,34)),"parallax "+key)
		ok(oldx.x<0 and oldx.y<0 and far.position.y<=0 and bank.position.y<=0 and boundary.x>=0 and boundary.y>=0 and near_end.x>=0 and near_end.y>=0,"frame edges "+key)
		var row := PackedStringArray([key])
		for plane in [far,layers_node._middle,layers_node._veil,bank]:
			row.append(plane.texture.resource_path if plane.visible else "")
		row.append_array([str(motion.x),str(motion.y),str(minf(-oldx.x,boundary.x)),str(minf(-far.position.y,boundary.y))])
		layers.store_csv_line(row)
	logbook.close()
	layers.close()
	ok(old_count==44 and gates==6 and ground_count==104,"room count")
	var b := file("P06/乙案落点.csv",true)
	var b_log := file("P06/乙案物理.csv")
	b_log.store_line("提案边,原室,落点X,落点Y,实际站面,静止步数,预留44后侧距,室内门已接通")
	b.get_csv_line()
	var min_margin := 2000
	while not b.eof_reached():
		var fields := b.get_csv_line()
		if fields.size()<9: continue
		var key := fields[2]
		var at := Vector2(fields[3].to_float(),fields[4].to_float())
		var motor := MOTOR.new()
		h._enter(key,Vector2i.ZERO)
		motor.reset(at,h.ground,false)
		var stable := 0
		for i in 60:
			motor.step(1.0/60.0,0,zeros,h.ground,h.stage.get("rings",[]),h.stage.get("springs",[]),false,false)
			if motor.floor_id==fields[5].to_int() and motor.pos.is_equal_approx(at): stable += 1
		var margin := fields[7].to_int()
		min_margin = mini(margin,min_margin)
		ok(stable==60 and margin>=0,"B "+fields[0]+key)
		b_log.store_csv_line([fields[0],key,fields[3],fields[4],str(motor.floor_id),str(stable),str(margin),"只测脚点"])
		n += 1
	b.close()
	b_log.close()
	ok(n==41,"B total")
	print("FLOORS ",ground_count," ORIGINAL_ARRIVALS ",old_count," B_POSITIONS ",n," STEPS ",60*n," MIN_HALF_MARGIN ",min_margin)
	summary = {"old":old_count,"b":n,"platforms":ground_count,"margin":min_margin}
	_measure_opening()
	await _forge()
	var fp := file("实测.json")
	summary["checks"] = checks
	summary["errors"] = failed
	fp.store_string(JSON.stringify(summary,"  "))
	fp.close()
	print("LAB_COUNTS checks=",checks," failures=",failed)
	lab.queue_free()
	await process_frame
	quit(1 if failed else 0)

func _measure_opening() -> void:
	var svg := Image.new()
	ok(svg.load_svg_from_string(EMBLEM.ART,2.0)==OK,"gate vector")
	var frame := file("P06/门洞净宽.csv")
	frame.store_line("距地面高度,原图开口,青萝潭新开口,站位预留44后单侧净余")
	var minimum := 200
	for up in range(15,86):
		var radius := 0
		for x in range(0,126):
			if svg.get_pixel(136+x,308-2*up).a>0.45 or svg.get_pixel(135-x,308-2*up).a>0.45: break
			radius += 1
		minimum = mini(minimum,radius)
		frame.store_csv_line([str(up),str(radius),str(radius*VIEW.GATE_WIDTH_GAIN),str((radius*VIEW.GATE_WIDTH_GAIN-44)*0.5)])
	frame.close()
	var opening := minimum*VIEW.GATE_WIDTH_GAIN
	ok(opening>=44,"unobstructed clear width")
	var leaves := ARCH.profile(170,183)
	var overhead := 171.0
	for v in leaves:
		if absf(v.x+170-243)<=22: overhead = minf(overhead,171-v.y)
	ok(overhead>152.0,"crown clear")
	for x in ARCH.STARTS:
		var shape := ARCH.profile(x,183 if x==170 else (170 if x==428 else 154))
		ok(Geometry2D.triangulate_polygon(shape).size()>0,"valid contour "+str(x))
	var portrait: Dictionary = h.hero.portrait
	var top_height := 0.0
	var max_width := 0.0
	var max_offset := 0.0
	var overlap := 0
	for pic: Dictionary in portrait.idle:
		var face := Image.new()
		ok(face.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/hero_actions_v2/"+pic.file))==OK,"idle pose")
		var bounds := face.get_used_rect()
		top_height = maxf(top_height,(float(pic.bottom)-bounds.position.y)*85/410)
		max_width = maxf(max_width,bounds.size.x*85/410.0)
		var center: float = h.hero.manifest.runtime_origin_px[0]
		for k in range(bounds.position.y,bounds.end.y,2):
			var elevation: float = (pic.bottom-k)*85.0/410.0
			if elevation<15.0: continue
			for j in range(bounds.position.x,bounds.end.x,2):
				if face.get_pixel(j,k).a < 0.45: continue
				var across := absf(j-center)*85.0/410.0
				max_offset = maxf(max_offset,across)
				if svg.get_pixel(136+roundi(across*2/VIEW.GATE_WIDTH_GAIN),308-roundi(2*elevation)).a>0.45: overlap+=1
	ok(overlap==0,"gate mask vs idle")
	summary["gate"]={"original":minimum,"new":opening,"top_clearance":overhead,"idle_count":portrait.idle.size(),"idle_max_height":top_height,"idle_max_width":max_width,"body_half_width":max_offset,"mask_hits":overlap}
	print("GATE ",summary.gate)

func _forge() -> void:
	var f = lab.yard("sealed")
	for i in 5: await physics_frame
	var shape: RectangleShape2D = f.player.get_child(0).shape
	var start := Transform2D(0.0,Vector2(612,519))
	ok(f.player.test_move(start,Vector2(96,0)),"closed gate blocks")
	ok(f._act("break_seal").ok,"open gate")
	for i in 3: await physics_frame
	ok(not f.player.test_move(start,Vector2(96,0)),"open gate clear")
	var measures := file("P19/站位实测.csv")
	measures.store_line("场景,目标,X,Y,落地,最近交互,局部光向,光强,角色朝向缩放")
	var groups := {"opened":["workers"],"rescued":["aliang"],"guided":["wedge"],"surveyed":["wood","left","right"],"braced":["wedge"],"core_taken":["forge"],"forging":["forge"],"axe_forged":["rock"],"completed":["exit"]}
	var count := 0
	for mode: String in groups:
		f.state.stage = mode
		f._update_world()
		for key: String in groups[mode]:
			var base: Vector2 = f.anchor(key)
			var samples := [-95,0,95] if key=="forge" else [0]
			for offset in samples:
				f.player.position = base+Vector2(offset,-2)
				f.player.velocity = Vector2.ZERO
				for i in 5: await physics_frame
				var light: Vector2 = f.player.hero_rig.sprite.material.get_shader_parameter("hearth")
				var where: Vector2 = f.player.position
				var found: String = f._nearby_target()
				ok(f.player.is_on_floor() and absf(where.y-520)<0.25 and found==key,"anchor "+key)
				if key=="forge":
					ok(light.x*signf(f.player.visual.scale.x)*signf(987-where.x)>0 and light.y>0,"light direction")
					ok((light.y>0.4)==(mode=="forging"),"temperature")
				measures.store_csv_line([mode,key,str(where.x),str(where.y),str(f.player.is_on_floor()),found,str(light.x),str(light.y),str(f.player.visual.scale.x)])
				count+=1
	measures.close()
	ok(shape.size==Vector2(30,58),"body")
	ok(f.player.z_index>=f.z_index and f.player.get_parent()==f,"yard draws before player")
	summary["forge"]={"samples":count,"body_w":shape.size.x,"body_h":shape.size.y,"beam_bottom":348,"floor_y":520,"headroom":172,"walk_width":96}
	print("WORKSHOP ",summary.forge)
