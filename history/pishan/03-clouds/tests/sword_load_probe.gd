extends SceneTree
func _initialize() -> void:call_deferred("_run")
func _run() -> void:
	var session:=preload("res://maps/painted_session.tscn").instantiate()
	session.save_path="user://load_probe_"+str(Time.get_ticks_usec())+".json"
	root.add_child(session)
	for i in 8:await physics_frame;await process_frame
	session._start_new()
	var map:Node2D=session.map
	map.apply_campaign({"progress":{"has_bow":true,"has_axe":true,"has_soul":true,"won":true},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{"central_split_open":true,"sword_encounter_cleared":true,"trial_cleared":true,"shortcut_open":true}})
	session._ending_shown=true
	for i in 8:await physics_frame;await process_frame
	map.enter_trial()
	for i in 5:await physics_frame;await process_frame
	session._save_and_title()
	session._continue_game()
	for i in 10:await physics_frame;await process_frame
	print("PROBE ",JSON.stringify({"state":map.world_state,"floor":map.player.is_on_floor(),"flow":map.central_split.contains_player(),"frozen":map.player.controls_frozen,"position":str(map.player.position),"spawn":str(map.landmark_position("spawn")),"trial_active":map.trial_active,"velocity":str(map.player.velocity)}))
	Input.action_press("move_right")
	for i in 12:await physics_frame;await process_frame
	Input.action_release("move_right")
	print("MOVED ",map.player.position," frozen=",map.player.controls_frozen)
	quit()
