extends SceneTree
func _initialize() -> void:call_deferred("_run")
func _run() -> void:
	var viewport:=SubViewport.new()
	viewport.size=Vector2i(1280,720)
	root.add_child(viewport)
	var session:=preload("res://maps/painted_session.tscn").instantiate()
	session.save_path="user://ui_probe_"+str(Time.get_ticks_usec())+".json"
	viewport.add_child(session)
	for i in 8:await physics_frame;await process_frame
	session._start_new()
	session.map.enter_sword_trial()
	for i in 8:await physics_frame;await process_frame
	var room:Node2D=session.map.sword_trial
	print("BEFORE")
	for label in room._hud.find_children("*","Label",true,false):print(label.text," rect=",label.get_global_rect())
	for i in 5:room.guardian.hit()
	for i in 12:await physics_frame;await process_frame
	print("AFTER")
	for label in room._hud.find_children("*","Label",true,false):print(label.text," rect=",label.get_global_rect())
	quit()
