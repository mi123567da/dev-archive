extends SceneTree

## Integration coverage for the supplied Seedance Actor and the real player body.
const PLAYER_SCRIPT := preload("res://tests/hero_actions_v2_player_fixture.gd")
const EXPECTED_VISUAL_SCALE := 72.0 / 410.0
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot", &"sword", &"sprint", &"crouch"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var world := Node2D.new()
	root.add_child(world)
	var floor_body := StaticBody2D.new()
	var floor_shape := CollisionShape2D.new()
	var floor_rect := RectangleShape2D.new()
	floor_rect.size = Vector2(6000, 40)
	floor_shape.shape = floor_rect
	floor_body.position = Vector2(0, 20)
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	var player := CharacterBody2D.new()
	player.set_script(PLAYER_SCRIPT)
	player.position = Vector2(0, -2)
	world.add_child(player)
	await _settle(36)

	var visual: Node2D = player.visual
	var actor: Node2D = player.hero_rig
	var sprite: AnimatedSprite2D = actor.sprite
	_check(player.is_on_floor(), "actual player settles on collision floor")
	_check(visual.is_visible_in_tree() and actor.is_visible_in_tree() and sprite.is_visible_in_tree(), "Seedance Actor sprite is the visible player visual")
	_check(actor.get_parent() == visual and sprite.get_parent() == actor, "shared AnimatedSprite2D is owned by the live actor rig")
	_check(is_equal_approx(absf(visual.scale.x), EXPECTED_VISUAL_SCALE) and is_equal_approx(visual.scale.y, EXPECTED_VISUAL_SCALE), "video visual uses the authored 72/410 world scale")
	_check(player.facing == 1 and visual.scale.x < 0.0, "left-authored video begins mirrored toward the right")
	_check(sprite.sprite_frames == actor.shared_frames and sprite.sprite_frames.get_frame_count(&"run") > 1, "runtime sprite uses shared manifest-backed frame resources")
	_check(actor.motion_state == &"idle" and sprite.animation == &"idle", "stationary character enters Seedance idle")
	_check(_feet_aligned(player, sprite), "grounded silhouette bottom transforms to the player foot within one world unit")

	var idle_frames := {}
	for index in 45:
		await _settle(1)
		idle_frames[sprite.frame] = true
	_check(idle_frames.size() >= 3, "idle breathing changes source frames over time")

	var start_x: float = player.position.x
	Input.action_press(&"move_right")
	await _settle(8)
	_check(player.position.x > start_x + 30.0 and is_equal_approx(player.velocity.x, 390.0), "full keyboard input moves the real body at 390")
	_check(actor.motion_state == &"run" and sprite.animation == &"run", "full keyboard speed selects the run clip")
	_check(player.facing == 1 and visual.scale.x < 0.0, "right-facing mirror stays correct while running")
	var run_frames := {}
	for index in 22:
		await _settle(1)
		run_frames[sprite.frame] = true
	_check(run_frames.size() >= 3, "run clip advances through frames during movement")
	Input.action_release(&"move_right")

	start_x = player.position.x
	Input.action_press(&"move_right", 0.5)
	await _settle(8)
	_check(is_equal_approx(player.velocity.x, 195.0) and player.position.x > start_x + 20.0, "half-axis input moves the real body at half speed")
	_check(actor.motion_state == &"walk" and sprite.animation == &"walk", "simulated half-axis speed selects the walk clip")
	Input.action_release(&"move_right")
	await _settle(2)

	Input.action_press(&"move_left")
	await _settle(8)
	_check(player.velocity.x == -390.0 and player.facing == -1 and visual.scale.x > 0.0, "left input moves at full speed and flips the video")
	var frozen_position: Vector2 = player.position
	var frozen_frame := sprite.frame
	player.controls_frozen = true
	await _settle(12)
	_check(player.position.is_equal_approx(frozen_position) and player.velocity.is_zero_approx(), "pause freezes body position despite held input")
	_check(sprite.frame == frozen_frame, "pause freezes the Seedance frame")
	_check(_feet_aligned(player, sprite), "pause retains grounded silhouette foot alignment")
	player.controls_frozen = false
	await _settle(4)
	_check(player.position.x < frozen_position.x and actor.motion_state == &"run", "resuming restores movement and animation updates")
	Input.action_release(&"move_left")
	await _settle(3)
	await _check_fast_movement(player, actor, sprite)
	await _check_crawl(player, actor, sprite)

	var takeoff_y: float = player.position.y
	Input.action_press(&"jump")
	await _settle(1)
	Input.action_release(&"jump")
	_check(player.velocity.y < -500.0 and player.position.y < takeoff_y and player.jumps_used == 1, "first jump retains real upward physics and jump count")
	_check(actor.motion_state == &"rise" and sprite.animation == &"jump" and sprite.frame == 2, "first jump push-off: %s/%d" % [sprite.animation, sprite.frame])
	await _settle(10)
	Input.action_press(&"jump")
	await _settle(1)
	Input.action_release(&"jump")
	_check(player.velocity.y < -500.0 and player.jumps_used == 2, "second jump preserves its real upward impulse")
	_check(actor.motion_state == &"rise" and sprite.frame in _phase_frames(actor, "rise"), "second jump rise phase: state=%s animation=%s frame=%d range=%s" % [actor.motion_state, sprite.animation, sprite.frame, _phase_frames(actor, "rise")])

	var seen_states := {"rise": true}
	var landed := false
	for index in 120:
		await _settle(1)
		seen_states[String(actor.motion_state)] = true
		if player.is_on_floor():
			landed = true
			break
	_check(seen_states.has("airborne") and seen_states.has("fall"), "jump passes through airborne and falling visual phases")
	_check(landed and player.jumps_used == 0, "landing restores the physical floor contact and air-jump count")
	_check(actor.motion_state == &"land" and sprite.animation == &"jump" and sprite.frame == 11, "first ground contact: %s/%d" % [sprite.animation, sprite.frame])
	await _settle(24)
	_check(actor.motion_state == &"idle" and sprite.animation == &"idle", "landing recovery settles into idle breathing")

	# A real vertical wall contact exercises the wall state without replacing the floor checks.
	var wall := StaticBody2D.new()
	wall.set_meta("wall_climbable", true)
	wall.position = player.position + Vector2(52.0, -130.0)
	var wall_shape := CollisionShape2D.new()
	var wall_rect := RectangleShape2D.new()
	wall_rect.size = Vector2(24.0, 280.0)
	wall_shape.shape = wall_rect
	wall.add_child(wall_shape)
	world.add_child(wall)
	Input.action_press(&"move_right")
	Input.action_press(&"jump")
	await _settle(3)
	Input.action_release(&"jump")
	var wall_seen := false
	for index in 24:
		await _settle(1)
		if int(player.get("_wall_direction")) != 0 and float(player.get("_wall_cling_time")) > 0.0:
			wall_seen = true
			break
	_check(wall_seen, "player reaches a real climbable wall cling")
	if wall_seen:
		_check(actor.motion_state == &"wall" and sprite.animation == &"wall" and sprite.frame == 0, "wall entry: %s/%d" % [sprite.animation, sprite.frame])
		await _settle(12)
		var expected_pose := 1 if absf(player.velocity.y) < 25.0 else 2
		_check(actor.motion_state == &"wall" and sprite.animation == &"wall" and sprite.frame == expected_pose, "wall after 12 ticks: %s/%d vy=%.2f expected=%d" % [sprite.animation, sprite.frame, player.velocity.y, expected_pose])
	Input.action_release(&"move_right")
	await _settle(36)
	_check(player.is_on_floor(), "releasing the wall returns the player to the floor")
	Input.action_press(&"move_right")
	Input.action_press(&"jump")
	await _settle(1)
	Input.action_release(&"jump")
	await _settle(5)
	_check(actor.motion_state == &"wall" and sprite.frame == 1, "second contact settles into the wall hold")
	Input.action_release(&"move_right")
	Input.action_press(&"move_left")
	Input.action_press(&"jump")
	await _settle(1)
	Input.action_release(&"jump")
	Input.action_release(&"move_left")
	_check(player.velocity.x < 0.0 and player.velocity.y < -500.0 and actor.motion_state == &"rise"
		and sprite.animation == &"wall" and sprite.frame == 3, "wall kick shows push-off on the impulse tick")
	_check(player.facing == -1 and visual.scale.x < 0.0, "reversing input keeps the pushing foot toward the wall")
	await _settle(5)
	_check(sprite.animation == &"jump" and sprite.frame == 3, "wall push-off joins the existing rising jump")
	_check(visual.scale.x > 0.0, "the rising pose faces away after the foot releases")
	player.controls_frozen = true
	await _settle(2)
	player.controls_frozen = false
	world.queue_free()
	await _settle(2)
	print("V2_PHYSICS_COUNTS checks=%d failures=%d" % [checks, failures])
	if failures == 0:
		print("PASS: Seedance Actor scale, movement, clips, physics, pause, jumps and wall pose")
	quit(1 if failures else 0)

func _check_fast_movement(player: CharacterBody2D, actor: Node2D, sprite: AnimatedSprite2D) -> void:
	Input.action_press(&"move_right")
	await _settle(3)
	Input.action_release(&"move_right")
	await _settle(2)
	Input.action_press(&"move_right")
	await _settle(6)
	_check(is_equal_approx(player.velocity.x, 520.0) and sprite.animation == &"run", "double tap runs at 520")
	var phase: float = actor.locomotion_phase
	var start_x: float = player.position.x
	Input.action_press(&"sprint")
	await _settle(2)
	_check(is_equal_approx(player.velocity.x, 820.0) and sprite.animation == &"run", "Ctrl starts a running dash")
	await _settle(12)
	_check(is_equal_approx(player.velocity.x, 650.0) and sprite.animation == &"run", "held Ctrl continues a sprint")
	_check(is_equal_approx(actor.locomotion_phase, fposmod(phase + (player.position.x - start_x) / 351.0, 1.0)),
		"double tap, dash and sprint keep one continuous distance-based stride")
	Input.action_release(&"move_right")
	await _settle(2)
	_check(is_zero_approx(player.velocity.x) and sprite.animation == &"idle", "holding Ctrl at rest does not run in place")
	Input.action_release(&"sprint")
	await _settle(2)

func _check_crawl(player: CharacterBody2D, actor: Node2D, sprite: AnimatedSprite2D) -> void:
	Input.action_press(&"crouch")
	await _settle(2)
	_check(player.is_stealth_active() and actor.motion_state == &"crawl" and sprite.animation == &"crawl"
		and sprite.frame == 0, "stationary low stance starts on the grounded crawl pose")
	_check(not actor.play_action(&"sword") and sprite.animation == &"crawl", "low stance rejects a stale sword pose")
	Input.action_press(&"move_right")
	await _settle(20)
	Input.action_release(&"move_right")
	var phase: float = actor.locomotion_phase
	var pose: int = sprite.frame
	_check(phase > 0.0 and pose > 0 and _feet_aligned(player, sprite), "crawl advances with grounded travel")
	Input.action_press(&"sword")
	await _settle(3)
	Input.action_release(&"sword")
	_check(player.sword_combo_step == 0 and sprite.animation == &"crawl" and sprite.frame == pose
		and actor.locomotion_phase == phase, "a low stop keeps its pose and blocks sword input")
	player.controls_frozen = true
	await _settle(4)
	player.controls_frozen = false
	await _settle(2)
	_check(sprite.frame == pose and actor.locomotion_phase == phase, "pause and resume preserve the low pose")
	var start_x: float = player.position.x
	Input.action_press(&"move_right")
	await _settle(6)
	Input.action_release(&"move_right")
	_check(is_equal_approx(actor.locomotion_phase, fposmod(phase + (player.position.x - start_x) / actor.CRAWL_CYCLE_DISTANCE, 1.0)),
		"crawl resumes at the held phase")
	player.position.y -= 36.0
	player.reset_air_jumps()
	await _settle(2)
	_check(player.awaiting_spawn_contact and not player.is_on_floor() and not player.is_stealth_active()
		and sprite.animation == &"jump", "held low input does not fake floor contact during respawn")
	for tick in 30:
		await _settle(1)
		if player.is_on_floor():
			break
	_check(not player.awaiting_spawn_contact and player.is_stealth_active() and sprite.animation == &"crawl" and sprite.frame == 0
		and actor.locomotion_phase == 0.0, "respawn rechecks held low input with a fresh crawl cycle")
	Input.action_release(&"crouch")
	await _settle(2)
	_check(sprite.animation == &"idle" and player.sword_combo_step == 0, "standing does not replay the blocked sword")

func _phase_frames(actor: Node, phase: String) -> Array:
	var frames: Array = []
	var interval: Array = actor.manifest.clips.jump.phases[phase]
	for value in range(int(interval[0]), int(interval[1])+1):
		frames.append(value)
	return frames

func _feet_aligned(player: CharacterBody2D, sprite: AnimatedSprite2D) -> bool:
	var texture := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	var image := texture.get_image()
	var used := image.get_used_rect()
	# The repaint registration measures the silhouette above 18/255 alpha.
	for y in range(used.end.y - 1, used.position.y - 1, -1):
		for x in range(used.position.x, used.end.x):
			if image.get_pixel(x, y).a8 > 18:
				var error := absf(sprite.to_global(Vector2(x, y + 1)).y - player.global_position.y)
				print("FEET_ALIGNMENT %s/%d visible_bottom=%d raw_bottom=%d world_error=%.4f" % [sprite.animation, sprite.frame, y + 1, used.end.y, error])
				return error <= 1.0
	return false

func _settle(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
