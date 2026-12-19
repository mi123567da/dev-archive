extends SceneTree
var host := preload("res://lab/host.gd").new()
var leaving := false
func _initialize() -> void:
	call_deferred("_start")

func _start() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.title = "劈山 · 古道与工坊试走　F1 青萝潭　F2 落锤　F3 烛龙炉　F4 鹊羽桥　F5 忘川渡　F6 西峰全章　PgUp / PgDn 换室"
	auto_accept_quit = false
	root.close_requested.connect(_close)
	root.add_child(host)
	host.manual = true
	if "forge" in OS.get_cmdline_user_args(): host.yard()
	else: host.cave("fern",false)
	print("TRAIL_READY ", "forge" if "forge" in OS.get_cmdline_user_args() else "fern")
	if DisplayServer.get_name()=="headless":
		for step in 12: await physics_frame
		await _close()

func _close() -> void:
	if leaving: return
	leaving = true
	host.process_mode = Node.PROCESS_MODE_DISABLED
	for channel in host.find_children("*","AudioStreamPlayer",true,false):
		channel.stop()
		channel.stream = null
	host.queue_free()
	await process_frame
	var deadline := Time.get_ticks_msec()+150
	while Time.get_ticks_msec()<deadline:
		OS.delay_msec(4)
		await process_frame
	print("TRAIL_CLOSED")
	quit()
