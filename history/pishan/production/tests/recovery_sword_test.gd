extends SceneTree
const SESSION := preload("res://maps/painted_session.tscn")
var session: Node2D
var map: Node2D
var player: CharacterBody2D
var room: Node2D
var failures := 0
var hit_frames: Array = []
var health_events: Array = []
var revivals := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	session=SESSION.instantiate()
	session.save_path="user://sword_"+str(Time.get_ticks_usec())+".json"
	root.add_child(session)
	await _ticks(8)
	session._start_new()
	map=session.map
	player=map.player
	room=map.sword_trial
	await _ticks(10)
	_check(map.shortcuts.text.contains("挥剑") and map.controls.prompt("sword").get_slice(" / ",0)=="K" and InputMap.action_has_event("sword_pointer",map.controls._left_mouse_binding()), "fresh game discovers default K sword control")
	await _old_controls()
	var spawn: Vector2 = player.global_position
	_key(KEY_D,true)
	await _ticks(82)
	_key(KEY_D,false)
	_check(player.global_position.x>spawn.x+480 and not map.trial_active and map.recoveries==0,"optional encounter does not block actual main-road walking")
	await _walk_x(map.sword_entry.x)
	_check(map.hint.text.contains("剑术切磋"),"walking to right foothill shows optional encounter prompt")
	await _tap(KEY_E)
	_check(map.trial_active and room.active and not map.trial.active and not map.has_bow,"real E enters sword encounter before obtaining bow")
	_check(not player.can_shoot and room.health==3,"sword encounter uses existing health and excludes bow input")
	# Geometry cases freeze only the enemy loop; player input and physics remain live.
	room.set_physics_process(false)
	await _pose(430,1)
	await _tap(KEY_K)
	_check(room.guardian.health==5,"out-of-range sword does not damage target")
	await _ticks(30)
	await _pose(660,1)
	await _tap(KEY_K)
	_check(room.guardian.health==5,"target behind facing is not hit")
	await _ticks(30)
	await _pose(500,1)
	_key(KEY_K,true)
	await _ticks(2)
	_check(room.guardian.health==4,"one in-range press removes exactly one health")
	_check(player._sword_flash>0 and room.guardian._hit_flash>0,"swing and target hit have visible timed feedback")
	await _ticks(65)
	_check(room.guardian.health==4,"holding attack does not repeat damage")
	_key(KEY_K,false)
	await _ticks(2)
	await _tap(KEY_K)
	_check(room.guardian.health==3,"released fresh press can attack after cooldown")
	await _tap(KEY_K)
	_check(room.guardian.health==3,"rapid re-press within cooldown cannot damage again")
	await _ticks(30)
	var wall:=StaticBody2D.new()
	wall.position=Vector2(540,620)
	var shape:=CollisionShape2D.new()
	var rect:=RectangleShape2D.new()
	rect.size=Vector2(10,90)
	shape.shape=rect
	wall.add_child(shape)
	room.add_child(wall)
	await _ticks(3)
	var before_wall: int = room.guardian.health
	_check(before_wall > 0,"guardian remains alive before the isolated wall strike")
	await _tap(KEY_K)
	_check(room.guardian.health==before_wall,"solid wall blocks sword hit even inside range")
	wall.queue_free()
	await _ticks(30)
	for i in 3:
		await _tap(KEY_K)
		await _ticks(30)
	_check(room.trial_won and room.guardian.health==0,"finite sword strikes defeat the existing guardian")
	await _tap(KEY_K)
	_check(room.guardian.health==0 and not room.guardian.visible,"defeated target cannot receive further damage")
	_check(map.world_state.get("sword_encounter_cleared",false) and not map.world_state.get("trial_cleared",false) and not map.world_state.get("central_split_open",false),"sword completion uses independent world state")
	room.set_physics_process(true)
	var health: int=room.health
	await _ticks(140)
	_check(room.health==health and room._enemy_projectiles.is_empty(),"dead enemy stops attacking")
	room._start_trial_round()
	room.set_physics_process(false)
	await _pose(500,1)
	session._toggle_menu()
	await _tap(KEY_K)
	_check(room.guardian.health==5 and player.controls_frozen,"pause menu prevents sword damage")
	session._toggle_menu()
	await _ticks(3)
	var valid_path: String=session.save_path
	session.save_path="user://absent_sword_test_directory/save.json"
	_check(not session._save_current(),"isolated save-error fixture reports failure")
	_key(KEY_K,true)
	await _ticks(8)
	_check(session._save_error.visible and player.controls_frozen and room.guardian.health==5,"save-error modal prevents sword attacks")
	session._save_error.hide()
	session.save_path=valid_path
	await _ticks(5)
	_check(room.guardian.health==5,"held modal input does not attack on dismissal")
	_key(KEY_K,false)
	await _ticks(3)
	await _tap(KEY_K)
	_check(room.guardian.health==4,"fresh attack works after error dismissal")
	# Real enemy projectiles, without directly invoking the damage function.
	# Start a separate uncleared failure fixture after the geometry victory.
	map.world_state.erase("sword_encounter_cleared")
	room.world_state={"trial_cleared":false,"shortcut_open":false}
	session._save_current()
	room._start_trial_round()
	await _pose(250,1)
	room.player_damaged.connect(func(hp:int): health_events.append(hp);hit_frames.append(Engine.get_physics_frames()))
	room.player_revived.connect(func(): revivals+=1)
	room.set_physics_process(true)
	for i in 1200:
		await _ticks(1)
		if not room.active:break
	_check(health_events==[2,1,0,2,1,0] and revivals==1,"real bolts exercise three health, one revival and second failure")
	var safe_intervals:=true
	for i in range(1,hit_frames.size()):
		if hit_frames[i]-hit_frames[i-1]<54:safe_intervals=false
	_check(safe_intervals and hit_frames.size()==6,"invulnerability prevents closely spaced repeated damage")
	await _ticks(10)
	_check(not map.trial_active and player.is_on_floor() and not player.controls_frozen,"failed encounter safely returns to optional entrance")
	_check(map.message.text.contains("重试"),"failure explains retry")
	await _tap(KEY_E)
	_check(room.active and room.health==3 and not room.revived,"failed sword encounter can be retried")
	# Walk into range and use timed real key presses; no position assignments here.
	for frame in 640:
		_key(KEY_D,player.position.x<500)
		_key(KEY_K,frame%30==0)
		await _ticks(1)
		if room.trial_won:break
	_key(KEY_D,false)
	_key(KEY_K,false)
	_check(room.trial_won,"actual movement plus sword input wins retry after revival reset")
	session._toggle_menu()
	session._save_and_title()
	await _ticks(4)
	session._continue_game()
	await _ticks(10)
	_check(not map.trial_active and map.world_state.get("sword_encounter_cleared",false) and player.is_on_floor(),"saving inside encounter and continuing restores safe overworld state")
	await _walk_x(map.sword_entry.x)
	await _tap(KEY_E)
	_check(room.active and room.trial_won and not room.guardian.visible and room._enemy_projectiles.is_empty(),"re-entering cleared encounter stays peaceful")
	await _tap(KEY_E)
	session._save_and_title()
	session._confirm_new()
	await _ticks(2)
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await _ticks(10)
	_check(not map.world_state.get("sword_encounter_cleared",false) and not map.has_bow and player.is_on_floor(),"new journey resets independent sword completion")
	await _walk_x(map.sword_entry.x)
	await _tap(KEY_E)
	_check(room.active and not room.trial_won and room.guardian.health==5,"new journey re-entry creates a live reset encounter")
	_check(is_instance_valid(room.gate),"reset encounter restores its boundary after a prior victory")
	await _tap(KEY_E)
	# Late-campaign fixture checks that both optional wins preserve the central route.
	map.apply_campaign({"progress":{"has_bow":true,"has_axe":true,"has_soul":true,"won":true},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{"central_split_open":true}})
	session._ending_shown=true
	await _ticks(8)
	map.enter_sword_trial()
	room.set_physics_process(false)
	await _pose(500,1)
	for i in 5:
		await _tap(KEY_K)
		await _ticks(30)
	_check(map.world_state.get("sword_encounter_cleared",false) and map.central_split.opened and not map.world_state.get("trial_cleared",false),"sword victory preserves open central route without granting bow-trial reward")
	room.exit()
	await _ticks(4)
	map.enter_trial()
	await _ticks(6)
	# Each arrow is released separately. A hit interrupts a held draw.
	for arrow in 10:
		if map.trial.trial_won: break
		for tick in 20:
			if player.hero_rig.sprite.animation != &"hurt": break
			await _ticks(1)
		_key(KEY_J,true)
		await _ticks(30)
		_key(KEY_J,false)
		await _ticks(21)
		print("drawing release ",arrow+1," guardian=",map.trial.guardian.health," shots=",player.shots_fired," hp=",map.trial.health)
	_check(map.trial.trial_won and map.world_state.get("sword_encounter_cleared",false) and map.central_split.opened,"real bow victory preserves sword completion and central opening")
	session._save_and_title()
	session._continue_game()
	await _ticks(10)
	var safe_spawn:bool = player.is_on_floor() or (map.central_split.contains_player() and player.global_position.distance_to(map.landmark_position("spawn"))<10)
	_check(not map.trial_active and safe_spawn and not player.controls_frozen and map.world_state.get("sword_encounter_cleared",false) and map.world_state.get("trial_cleared",false) and map.central_split.opened,"continue retains all three independent states on ground or the legitimate open updraft")
	var loaded_position:Vector2=player.global_position
	_key(KEY_D,true)
	await _ticks(10)
	_key(KEY_D,false)
	_check(player.global_position.x>loaded_position.x+40 and not player.controls_frozen,"loaded updraft checkpoint remains movable rather than stuck")
	session._save_and_title()
	session._confirm_new()
	await _ticks(2)
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await _ticks(10)
	_check(not map.world_state.get("sword_encounter_cleared",false) and not map.world_state.get("trial_cleared",false) and not map.central_split.opened,"new journey resets sword, bow-trial and central state together")
	print("SWORD_FAILURES=",failures," hit_frames=",hit_frames)
	quit(0 if failures==0 else 1)

func _old_controls() -> void:
	var c: Node=map.controls
	var config:=ConfigFile.new()
	for action in c.ACTIONS:
		if action=="sword":continue
		var keys: Array=c._keyboard_events[action].duplicate()
		var buttons: Array=c._joy_events[action].duplicate()
		if action=="jump":
			var k:=InputEventKey.new();k.physical_keycode=KEY_K;keys=[k]
			var b:=InputEventJoypadButton.new();b.button_index=JOY_BUTTON_B;buttons=[b]
		if action=="shoot":
			var k:=InputEventKey.new();k.physical_keycode=KEY_L;keys=[k]
		config.set_value("keyboard",action,c._encode_events(keys))
		config.set_value("gamepad",action,c._encode_events(buttons))
	var old_path:="user://old_controls_"+str(Time.get_ticks_usec())+".cfg"
	config.save(old_path)
	c.settings_path=old_path
	c._load_bindings();c._apply_bindings();c._refresh_buttons()
	_check(c.prompt("jump")=="K" and c.prompt("shoot")=="L" and c.prompt("sword").get_slice(" / ",0)=="F" and InputMap.action_has_event("sword_pointer",c._left_mouse_binding()),"old custom keys survive migration and sword finds a free key")
	_check(c._joy_events.sword[0].button_index==JOY_BUTTON_RIGHT_SHOULDER,"old gamepad B binding is preserved without sword conflict")
	c.settings_path="user://new_controls_"+str(Time.get_ticks_usec())+".cfg"
	c._restore_defaults()
	await _ticks(2)

func _pose(x:float, direction:int) -> void:
	player.position=Vector2(x,653)
	player.reset_air_jumps()
	player.facing=direction
	await _ticks(3)

func _walk_x(x:float) -> void:
	for i in 150:
		var dx:=x-player.global_position.x
		if absf(dx)<8:break
		_key(KEY_D,dx>0);_key(KEY_A,dx<0)
		await _ticks(1)
	_key(KEY_D,false);_key(KEY_A,false)
	await _ticks(4)

func _key(code:Key, down:bool) -> void:
	var event:=InputEventKey.new()
	event.keycode=code;event.physical_keycode=code;event.pressed=down
	Input.parse_input_event(event)

func _tap(code:Key) -> void:
	_key(code,true);await _ticks(2);_key(code,false);await _ticks(2)

func _ticks(count:int) -> void:
	for i in count:await physics_frame;await process_frame

func _check(ok:bool,label:String) -> void:
	if ok:print("PASS: ",label)
	else:failures+=1;printerr("FAIL: ",label)
