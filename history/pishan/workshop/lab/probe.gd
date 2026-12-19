extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var paper := ColorRect.new()
	paper.size = Vector2(80,80)
	paper.color = Color("19bf77")
	root.add_child(paper)
	await process_frame
	await RenderingServer.frame_post_draw
	var data := root.get_texture().get_image()
	var ok := not data.is_empty() and data.get_pixel(42,42).g > 0.67
	print(data.get_size(), " ", data.get_pixel(42,42), " ", OS.get_user_data_dir())
	if ok: print("RENDER_OK")
	quit(0 if ok else 1)
