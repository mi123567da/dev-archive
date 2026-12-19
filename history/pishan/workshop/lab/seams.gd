extends SceneTree
const HOST := preload("res://lab/host.gd")
var lab := HOST.new()

func _initialize() -> void:
	call_deferred("_frames")

func _frames() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.add_child(lab)
	var here := ProjectSettings.globalize_path("res://../运行记录/1218/P20/双端").simplify_path()+"/"
	DirAccess.make_dir_recursive_absolute(here)
	var h = lab.cave("fern")
	h.set_physics_process(false)
	h._panels.hide()
	var record := FileAccess.open(here+"脚点.csv",FileAccess.WRITE)
	record.store_line("本室,原图对室,脚X,脚Y,站面,截图")
	var count := 0
	var passed := 0
	for edge in HOST.GRAPH.LINKS:
		if edge[2]=="axe": h.opened.append(HOST.GRAPH.between(edge[0],edge[1]))
	for key: String in HOST.GRAPH.ROOMS:
		for dir: Vector2i in HOST.GRAPH.ends(key):
			h._enter(key,dir)
			h.time = 1.25
			h.invulnerable = 0.0
			h._update_pose(0.0)
			h._panels.hide()
			var other: String = h.portals[dir].key
			await process_frame
			await RenderingServer.frame_post_draw
			var photo := root.get_texture().get_image()
			var name := key+"-"+other+".jpg"
			if h.motor.floor_id>=0 and photo.save_jpg(here+name,0.94)==OK: passed+=1
			count+=1
			record.store_csv_line([key,other,str(h.motor.pos.x),str(h.motor.pos.y),str(h.motor.floor_id),name])
	record.close()
	lab.queue_free()
	await process_frame
	print("EDGE_PAIRS ",count," saved=",passed)
	if count==44 and passed==44: print("RENDER_OK")
	quit(0 if count==44 and passed==44 else 1)
