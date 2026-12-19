extends SceneTree

const ACTOR := preload("res://character/visual_v2/hero_actor_v2.gd")
const PLAYER := preload("res://player.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var actor := ACTOR.new()
	root.add_child(actor)
	_check_gait(actor, 195.0, 64, [32, 28, 60])
	_check_gait(actor, 390.0, 54, [27, 24, 51])
	actor.reset_motion()
	actor.update_motion(false, 390.0, 20.0, false, 1.0 / 60.0)
	check(actor.motion_state == &"fall", "walking off a ledge enters descent without apex poses")
	_check_same_canvas_replacement(actor)
	actor.free()
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot", &"sword"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var floor_body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(6000.0, 40.0)
	shape.shape = rect
	floor_body.add_child(shape)
	floor_body.position.y = 20.0
	root.add_child(floor_body)
	for rate in [30, 60]:
		await _check_real_jump(rate, false)
		await _check_real_jump(rate, true)
	floor_body.free()
	print("HERO_LOCOMOTION_TIMING failures=", failures)
	quit(1 if failures else 0)

func _check_gait(actor: Node2D, speed: float, cycle_ticks: int, expected_boundaries: Array) -> void:
	actor.reset_motion()
	var poses := PackedInt32Array()
	for i in range(cycle_ticks * 2 + 1):
		actor.update_motion(true, speed, 0.0, false, 1.0 / 60.0)
		poses.append(actor.sprite.frame)
	var runs: Array = []
	for i in poses.size():
		if i == 0 or poses[i] != poses[i - 1]:
			runs.append([i, poses[i]])
	print("GAIT speed=", speed, " transitions(tick,pose)=", runs)
	check(poses[0] == 0 and poses[cycle_ticks] == 0 and poses[cycle_ticks - 1] == 15,
		"gait starts in contact and wraps after %d ticks" % cycle_ticks)
	var visits := PackedInt32Array()
	for i in cycle_ticks:
		if i == 0 or poses[i] != poses[i - 1]:
			visits.append(poses[i])
	check(visits == PackedInt32Array(range(16)), "all 16 stride poses play in order")
	check(poses.find(8) == expected_boundaries[0], "second receiving step starts at half-cycle")
	check(poses.find(7) == expected_boundaries[1] and poses.find(15) == expected_boundaries[2],
		"last poses before each receiving step start on the expected ticks")
	if speed > 260.0:
		for flight in [7, 15]:
			var ticks := poses.slice(0, cycle_ticks).count(flight)
			check(ticks == 3 or ticks == 4, "flight-shaped pose %d lasts one GIF beat at 60Hz" % flight)

func _check_same_canvas_replacement(actor: Node2D) -> void:
	# Swap an indexed pose on an independent resource. Timing does not sample pixel bounds.
	var replacement: SpriteFrames = actor.sprite.sprite_frames.duplicate()
	var original := replacement.get_frame_texture(&"run", 7)
	var substitute := GradientTexture2D.new()
	substitute.width = original.get_width()
	substitute.height = original.get_height()
	replacement.set_frame(&"run", 7, substitute)
	actor.sprite.sprite_frames = replacement
	actor.reset_motion()
	for i in 25:
		actor.update_motion(true, 390.0, 0.0, false, 1.0 / 60.0)
	check(actor.sprite.frame == 7 and replacement.get_frame_texture(&"run", actor.sprite.frame) == substitute,
		"same-canvas replacement is used at the original pose's timing landmark")

func _check_real_jump(rate: int, moving: bool) -> void:
	Engine.physics_ticks_per_second = rate
	var player := CharacterBody2D.new()
	player.set_script(PLAYER)
	player.position.y = -2.0
	root.add_child(player)
	await _ticks(6)
	check(player.is_on_floor(), "real player establishes floor contact")
	var start_y := player.position.y
	if moving:
		Input.action_press(&"move_right")
		await _ticks(12)
	Input.action_press(&"jump")
	await _ticks(1)
	Input.action_release(&"jump")
	var actor: Node2D = player.hero_rig
	var takeoff: float = player.velocity.y
	check(player.position.y < start_y and takeoff < -500.0 and actor.sprite.frame == 2,
		"grounded impulse immediately displays push-off pose 2")
	var air_frames: Array[int] = []
	var landing_frames: Array[int] = []
	var air_ticks := 0
	var landing_ticks := 0
	var contact_speed := 0.0
	var contact_x := 0.0
	var contact_y := 0.0
	var frame := 0
	for i in range(rate * 2):
		frame = actor.sprite.frame
		if not player.is_on_floor():
			air_ticks += 1
			if not air_frames.has(frame): air_frames.append(frame)
		elif actor.motion_state == &"land":
			if landing_ticks == 0:
				contact_speed = player.velocity.x
				contact_x = player.position.x
				contact_y = player.position.y
			landing_ticks += 1
			if not landing_frames.has(frame): landing_frames.append(frame)
		else:
			break
		await _ticks(1)
	print("JUMP rate=", rate, " moving=", moving, " air_ticks=", air_ticks,
		" takeoff_vy=", takeoff, " contact_vx=", contact_speed, " contact_y=", contact_y,
		" post_contact_dx=", player.position.x - contact_x, " air=", air_frames,
		" landing_ticks=", landing_ticks, " landing=", landing_frames, " next=", actor.sprite.animation, "/", frame)
	check(air_frames == [2, 3, 4, 5, 6, 7, 8, 9, 10], "air shows ordered push, rise, apex and pre-contact poses")
	check(landing_frames == ([11, 12] if moving else [11, 12, 13, 14, 15]),
		"actual floor contact starts first contact, then compression and appropriate recovery")
	check(actor.sprite.animation == (&"run" if moving else &"idle"), "recovery returns to held input")
	if moving:
		check(frame in [0, 8] and contact_speed == 390.0 and player.position.x > contact_x,
			"moving landing transfers into a contact pose without holding player movement")
		Input.action_release(&"move_right")
	check(landing_ticks == ceili(rate * (2.0 / 30.0 if moving else 0.135)),
		"recovery length is stable in seconds across tick rates")
	player.queue_free()
	await _ticks(2)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
