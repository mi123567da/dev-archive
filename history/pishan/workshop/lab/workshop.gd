extends SceneTree
const HOST := preload("res://lab/host.gd")
var lab := HOST.new()
var path := ""
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func _read() -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _run() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.transparent_bg = true
	root.add_child(lab)
	path = ProjectSettings.globalize_path("res://../运行记录/1218/P19/分层").simplify_path()+"/"
	DirAccess.make_dir_recursive_absolute(path)
	var logfile := FileAccess.open(path+"取样.csv",FileAccess.WRITE)
	logfile.store_line("状态,角色X,朝向,炉光UV,亮度,轮廓顶Y,轮廓底Y,角色实心像素,合成后异常像素,锤击数")
	for stage in ["core_taken","forging","strike"]:
		for x in [925,1020,1115]:
			var f = lab.yard("core_taken" if stage=="core_taken" else "forging")
			f.player.position = Vector2(x,518)
			f.player.facing = 1 if x<987 else -1
			for i in 22: await physics_frame
			f.set_process(false)
			f.player.set_physics_process(false)
			f._sun_time = 1.5
			f.forge_phase = 0.47
			f.camera.position = Vector2(1160,310)
			f.camera.force_update_scroll()
			if stage!="core_taken": f.meter.show_phase(0.47)
			if stage=="strike": f._interact()
			f.queue_redraw()
			var trace: Vector2 = f.player.hero_rig.sprite.material.get_shader_parameter("hearth")
			var final := await _read()
			if final.save_png(path+stage+"-"+str(x)+".png")!=OK: failed+=1
			f.hud.hide()
			f.self_modulate.a = 0
			for child in f.get_children():
				if child is Label: child.hide()
			f.queue_redraw()
			var actor := await _read()
			var dense := 0
			var obscured := 0
			var top := 720
			var bottom := 0
			for y in range(435,586):
				for u in range(x-560,x-480):
					var sample := actor.get_pixel(u,y)
					if sample.a<=0.10: continue
					top = mini(top,y)
					bottom = maxi(bottom,y)
					if sample.a<0.99: continue
					dense += 1
					var check := final.get_pixel(u,y)
					if absf(sample.r-check.r)+absf(sample.g-check.g)+absf(sample.b-check.b)>0.10: obscured+=1
			if dense<300 or bottom>574 or obscured>0 or (stage=="strike" and f.state.hammer_hits!=1):
				failed+=1
			if x==1020 or stage=="strike":
				if actor.save_png(path+stage+"-"+str(x)+"-角色.png")!=OK: failed+=1
			logfile.store_csv_line([stage,str(x),str(f.player.facing),str(trace.x),str(trace.y),str(top),str(bottom),str(dense),str(obscured),str(f.state.hammer_hits)])
			print(stage," ",x," mask=",dense," mismatches=",obscured," top=",top," bottom=",bottom," hits=",f.state.hammer_hits)
	logfile.close()
	lab.queue_free()
	await process_frame
	if failed==0: print("RENDER_OK")
	else: print("LAYER_FAILURES ",failed)
	quit(0 if failed==0 else 1)
