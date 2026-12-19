extends SceneTree


func _initialize() -> void:
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	frames.add_animation(&"idle")
	frames.add_animation(&"run")
	frames.set_animation_speed(&"run", 12.0)
	frames.set_animation_loop(&"run", true)
	for index in 24:
		var texture: Texture2D = load("res://assets/run/run_%02d.png" % index)
		if texture == null:
			printerr("Missing run frame %02d" % index)
			quit(1)
			return
		frames.add_frame(&"run", texture)
		if index == 0:
			frames.add_frame(&"idle", texture)
	var error := ResourceSaver.save(frames, "res://assets/run_frames.tres")
	if error != OK:
		printerr("Could not save run_frames.tres: %s" % error)
		quit(1)
		return
	print("Saved 24-frame run animation")
	quit()
