extends SceneTree
const ROOM := preload("res://combat/encounters_v2/encounter.tscn")
const GRIP_CONTRACT := "res://sword/sword_grip_contract.json"
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var room = ROOM.instantiate()
	room.auto_save = false
	root.add_child(room)
	await _frames(5)
	room.retry()
	await _frames(5)
	var player = room.player
	var enemy = room.enemies[0]
	# Keep the guard in range without bypassing collision or hit handling.
	enemy.set_physics_process(false)
	enemy.position = player.position + Vector2(52, 0)
	player.facing = 1
	var health: int = enemy.health
	var hits: Array[int] = []
	player.sword_swung.connect(func(count: int): hits.append(count))
	await _frames(2)

	var body: Sprite2D = player.get_node("SwordBodyExternalArt")
	var normal_body: AnimatedSprite2D = player.hero_rig.sprite
	var sword = player.sword_presentation
	var weapon: Sprite2D = sword.get_node("SourcePixels/MainHandSocket/HeldWeapon")
	var slash: Sprite2D = sword.get_node("SourcePixels/Slash")
	var contract: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GRIP_CONTRACT))
	var poses: Array = contract.clips.body_wave1_6.frames
	var grip_px := Vector2(contract.held_weapon.grip_px[0], contract.held_weapon.grip_px[1])
	var sampled: Array[int] = []
	var saw_recovery_fade := false
	_check(_normal_body_visible(normal_body), "normal character starts with visible artwork")

	Input.action_press("sword")
	await _frames(1)
	_check(enemy.health == health - 1 and hits == [1] and enemy._hurt_time > 0.0 and enemy.is_visible_in_tree(),
		"one real sword input damages a nearby guard once and starts its visible hit flash on contact")
	for tick in 36:
		var state: Dictionary = sword.debug_state()
		if state.running:
			var index: int = state.frame_index
			if index < 0 or index >= poses.size():
				_check(false, "active sword sample has a valid body frame index")
				break
			var pose: Dictionary = poses[index]
			var label := "sword sample %d at physics tick %d" % [index, tick]
			var fresh_sample: bool = sampled.is_empty() or sampled.back() != index
			if fresh_sample:
				sampled.append(index)
			var body_matches: bool = body.is_visible_in_tree() and body.texture != null and body.texture.resource_path == pose.body_frame_source
			var art_exclusive: bool = not normal_body.is_visible_in_tree() and not player.weapons_v2.is_visible_in_tree()
			if fresh_sample or not (body_matches and art_exclusive):
				_check(body_matches and art_exclusive, label + " displays only the expected sword body texture")
			var hand_px := Vector2(pose.main_hand_px[0], pose.main_hand_px[1])
			var hand_world := body.to_global(body.offset + hand_px)
			var weapon_matches: bool = weapon.is_visible_in_tree() and weapon.texture != null and weapon.texture.resource_path == contract.held_weapon.path \
				and weapon.modulate.a > 0.0 and weapon.to_global(grip_px).is_equal_approx(hand_world) \
				and is_equal_approx(weapon.get_parent().rotation_degrees, float(pose.rotation_deg)) \
				and body.scale.x < 0.0 and body.scale.y > 0.0
			if fresh_sample or not weapon_matches:
				_check(weapon_matches, label + " holds the mirrored blade at the body's hand socket")
			if index == 0 and fresh_sample:
				_check(slash.is_visible_in_tree() and slash.texture != null, "contact displays the textured slash")
			if index >= 3:
				if fresh_sample or slash.is_visible_in_tree():
					_check(not slash.is_visible_in_tree(), label + " has no lingering slash during recovery")
				if index == 5 and weapon.is_visible_in_tree() and weapon.modulate.a > 0.0 and weapon.modulate.a < 1.0:
					saw_recovery_fade = true
		await _frames(1)
	Input.action_release("sword")
	_check(sampled == [0, 1, 2, 3, 4, 5], "all six authored samples reach the visible body in order, including both recovery holds")
	_check(saw_recovery_fade, "the held sword fades during the final ready pose")
	_check(not sword.debug_state().running and not body.is_visible_in_tree() and not weapon.is_visible_in_tree() \
		and not slash.is_visible_in_tree() and _normal_body_visible(normal_body), "natural completion restores the normal character and clears the sword layers")
	_check(enemy.health == health - 1 and hits == [1], "holding sword through recovery does not repeat the hit")

	await _frames(2)
	player.facing = -1
	Input.action_press("sword")
	await _frames(1)
	Input.action_release("sword")
	_check(hits == [1, 0] and enemy.health == health - 1 and body.is_visible_in_tree() and weapon.is_visible_in_tree(),
		"a fresh swing facing away displays the sword without damaging the guard")
	room.set_paused(true)
	await _frames(2)
	_check(player.controls_frozen and not sword.debug_state().running and not body.is_visible_in_tree() \
		and not weapon.is_visible_in_tree() and not slash.is_visible_in_tree() and _normal_body_visible(normal_body),
		"pausing an active swing clears its layers and restores visible normal artwork")
	room.queue_free()
	await _frames(3)
	print("GUARD_SWORD failures=%d" % failures)
	quit(1 if failures else 0)

func _normal_body_visible(sprite: AnimatedSprite2D) -> bool:
	return sprite.is_visible_in_tree() and sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame) != null

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, message: String) -> void:
	if ok:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
