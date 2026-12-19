extends SceneTree
func _initialize() -> void: call_deferred("_run")
func _run() -> void:
	var scene:Node2D=load("res://main.tscn").instantiate()
	root.add_child(scene)
	for frame in 5:await process_frame
	var art:=load("res://world_art.gd")
	var valid:=0
	for room in scene.rooms:
		var grounded:Vector2=art._grounded_position(scene,room.decor_position)
		if grounded.x!=INF:valid+=1
		if room.id.begins_with("branch_") and room.id.ends_with("_00"):
			print("GROUND ",room.id," seed=",room.decor_position," result=",grounded)
	print("GROUND_VALID_ROOM_DECOR=",valid,"/",scene.rooms.size())
	scene.queue_free()
	for frame in 2:await process_frame
	quit()


