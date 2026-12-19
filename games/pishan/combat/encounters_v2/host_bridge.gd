extends RefCounted
## Optional adapter for painted_session.gd. No edits to the shared map/player/trial.
const SCENE := preload("res://combat/encounters_v2/encounter.tscn")

static func open(session: Node2D) -> Node2D:
	if not session.is_inside_tree() or not session.has_method("_save_current"):
		return null
	var map: Node2D = session.get("map")
	if not is_instance_valid(map) or not map.has_bow or map.trial_active or map.session_paused or map.map_open or map.controls.settings_open:
		return null
	# A second click cannot create another encounter; the session is already disabled.
	if session.process_mode == Node.PROCESS_MODE_DISABLED:
		return null
	var old_mode: int = session.process_mode
	var old_visible: bool = session.visible
	var camera: Camera2D = map.player.get_node("Camera2D")
	var layers: Array[Dictionary] = []
	_collect_layers(session,layers)
	var room := SCENE.instantiate()
	room.auto_save = false
	room.world_state = map.world_state.duplicate(true)
	room.controls_path = map.controls.settings_path
	room.save_path = session.save_path.get_base_dir().path_join("pishan_encounters_v2.json")
	room.persist_callback = func(updated: Dictionary) -> bool:
		if not is_instance_valid(session) or not is_instance_valid(map): return false
		map.world_state.merge(updated,true)
		return session._save_current()
	session.process_mode = Node.PROCESS_MODE_DISABLED
	session.hide()
	for entry in layers:
		entry.node.hide()
	var restore := func() -> void:
		if not is_instance_valid(session): return
		session.process_mode = old_mode
		session.visible = old_visible
		for entry in layers:
			if is_instance_valid(entry.node): entry.node.visible = entry.visible
		if is_instance_valid(camera):
			camera.make_current()
			camera.reset_smoothing()
		if is_instance_valid(map):
			map.controls._apply_bindings()
			map.player.suppress_gameplay_actions_once()
	room.exit_requested.connect(func(): room.queue_free())
	room.tree_exited.connect(restore, CONNECT_ONE_SHOT)
	session.get_parent().add_child(room)
	room.player.can_axe = map.has_axe
	room.controls._keyboard_events = map.controls._keyboard_events.duplicate(true)
	room.controls._joy_events = map.controls._joy_events.duplicate(true)
	room.controls.active_device = map.controls.active_device
	room.controls._apply_bindings()
	room.controls._refresh_buttons()
	room.controls.bindings_changed.connect(func():
		map.controls._keyboard_events = room.controls._keyboard_events.duplicate(true)
		map.controls._joy_events = room.controls._joy_events.duplicate(true)
		map.controls._refresh_buttons())
	room.controls.device_changed.connect(map.controls._set_device)
	var audio_bridge := session.get_node_or_null("AudioBridge")
	if is_instance_valid(audio_bridge):
		room.player.bullet_fired.connect(audio_bridge._on_arrow)
		room.player.sword_swung.connect(func(hits: int):
			if hits > 0: audio_bridge.notify_weapon_hit("sword"))
		room.player_damaged.connect(func(_health: int): audio_bridge.audio.play_event("hurt"))
		room.player.axe_landed.connect(func(_target: Node2D, _damage: int): audio_bridge.notify_weapon_hit("axe"))
	return room

static func _collect_layers(node: Node, result: Array[Dictionary]) -> void:
	for child in node.get_children():
		if child is CanvasLayer:
			result.append({"node": child,"visible": child.visible})
		_collect_layers(child,result)
