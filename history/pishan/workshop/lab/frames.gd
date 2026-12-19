extends SceneTree
const HOST := preload("res://lab/host.gd")
const OUT := "res://../运行记录/1218/"
var lab := HOST.new()
var count := 0
var failed := 0

func _initialize() -> void:
	call_deferred("_start")

func snap(path: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var pic := root.get_texture().get_image()
	var full := ProjectSettings.globalize_path(OUT+path+".png").simplify_path()
	DirAccess.make_dir_recursive_absolute(full.get_base_dir())
	if pic.is_empty() or pic.save_png(full) != OK:
		failed += 1
	else:
		count += 1

func _start() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.add_child(lab)
	var args := OS.get_cmdline_user_args()
	if "old" in args:
		printerr("08 baseline is read-only")
		quit(2)
		return
	var tag := "候选"
	var h = lab.cave("fern",false)
	h.set_physics_process(false)
	h.time = 1.5
	h.fade = 0
	h.intro = 0
	h.invulnerable = 0
	h._panels.queue_redraw(); h._update_pose(0)
	await snap("P06/实景/"+tag+"-入口")
	h.flags = {"bow":true,"axe":true,"soul":true,"won":false}
	h.goal = "summit"
	for room: String in HOST.GRAPH.ROOMS:
		h._enter(room,Vector2i.ZERO)
		h.time = 1.5
		h.fade = 0
		h.intro = 0
		h.invulnerable = 0
		h._panels.queue_redraw(); h._update_pose(0)
		await snap("P06/实景/"+tag+"-"+room)
	for mode in ["core_taken","forging"]:
		var f = lab.yard(mode)
		f.player.position = Vector2(1020,518)
		for i in 7: await physics_frame
		f.set_process(false)
		f.player.set_physics_process(false)
		f._sun_time = 1.5
		f.forge_phase = 0.47
		f.camera.position = Vector2(1160,310)
		f.camera.force_update_scroll()
		if mode == "forging": f.meter.show_phase(0.47)
		f.queue_redraw()
		await snap("P19/实景/"+tag+"-"+mode)
		f.player.hide()
		f.hud.hide()
		f.queue_redraw()
		await snap("P19/实景/"+tag+"-布景-"+mode)
	lab.queue_free()
	await process_frame
	print("render size=",root.size," captures=",count," failures=",failed)
	if count == 22 and failed == 0:
		print("RENDER_OK")
		quit()
	else: quit(1)


