extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed_scene: PackedScene = load("res://main.tscn")
	_check(packed_scene != null, "map scene must load")
	var map: Node2D = packed_scene.instantiate()
	root.add_child(map)
	await physics_frame
	var player: CharacterBody2D = map.player
	var rig := player.get("hero_rig") as Node2D
	var visual := player.get("visual") as Node2D
	var animator := rig.get_node("AnimationPlayer") as AnimationPlayer
	var walk := animator.get_animation(&"walk")
	_check(rig.is_visible_in_tree() and visual.is_visible_in_tree(), "native character rig is visible in the map")
	_check(walk.get_track_count() == 144, "native walk has 144 tracks")
	_check(walk.track_get_key_count(0) == 12 and is_equal_approx(walk.length, 1.0), "walk has 12 authored poses over one second")
	_check(walk.loop_mode == Animation.LOOP_LINEAR, "native walk loops")
	_check(map.get("map_overview") != null and map.get("map_panel") != null,
		"runtime map overview is available")

	var right_key := InputEventKey.new()
	right_key.physical_keycode = KEY_RIGHT
	_check(InputMap.event_is_action(right_key, &"move_right"), "right arrow is mapped")
	var left_key := InputEventKey.new()
	left_key.physical_keycode = KEY_LEFT
	_check(InputMap.event_is_action(left_key, &"move_left"), "left arrow is mapped")

	var start_x := player.global_position.x
	Input.action_press(&"move_right")
	for index in 5:
		await physics_frame
	_check(player.global_position.x > start_x, "right moves on the map")
	_check(animator.assigned_animation == &"walk" and animator.is_playing(), "right plays native walk")
	_check(visual.scale.x < 0 and player.get("facing") == 1, "right reflects left-authored parts around foot origin")
	Input.action_release(&"move_right")
	await physics_frame
	await physics_frame
	_check(animator.assigned_animation == &"idle" and not animator.is_playing(), "stopping holds native idle")

	start_x = player.global_position.x
	Input.action_press(&"move_left")
	for index in 5:
		await physics_frame
	Input.action_release(&"move_left")
	_check(player.global_position.x < start_x, "left moves on the map")
	_check(animator.assigned_animation == &"walk" and animator.is_playing() and visual.scale.x > 0, "left plays authored native walk")
	var controls: Node = map.get("controls")
	controls._open_menu()
	var frozen_position := player.global_position
	var frozen_phase := animator.current_animation_position
	for index in 8:
		await physics_frame
		await process_frame
	_check(player.get("controls_frozen") and player.global_position.is_equal_approx(frozen_position), "actual settings overlay freezes the player")
	_check(not animator.is_playing() and is_equal_approx(animator.current_animation_position, frozen_phase), "actual settings overlay freezes the native animation")
	controls._close_menu()
	Input.action_press(&"move_left")
	for index in 4:
		await physics_frame
		await process_frame
	_check(animator.is_playing(), "closing actual settings lets walk resume")
	var map_event := InputEventAction.new()
	map_event.action = &"map"
	map_event.pressed = true
	Input.parse_input_event(map_event)
	await process_frame
	frozen_position = player.global_position
	frozen_phase = animator.current_animation_position
	for index in 8:
		await physics_frame
		await process_frame
	_check(map.get("map_open") and player.global_position.is_equal_approx(frozen_position), "actual map overlay freezes movement")
	_check(not animator.is_playing() and is_equal_approx(animator.current_animation_position, frozen_phase), "actual map overlay freezes native walk")
	Input.action_release(&"move_left")
	print("PASS: runtime overview and real map movement with visible native walk rig")
	quit()


func _check(condition: bool, message: String) -> void:
	if not condition:
		printerr("FAIL: " + message)
		quit(1)
