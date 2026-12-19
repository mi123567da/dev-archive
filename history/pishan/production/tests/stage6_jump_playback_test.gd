extends SceneTree

const PLAYER = preload("res://player.gd")
var failures := 0
var traces: Array = []
var captures := {}
var output_dir := ""

func _initialize() -> void:
	root.unfocusable = true
	if DisplayServer.get_name() != "headless": root.hide()
	call_deferred("run")

func run() -> void:
	var expected := OS.get_environment("PISHAN_STAGE6_TEST_APPDATA").replace("\\", "/")
	if expected.is_empty() or not OS.get_user_data_dir().replace("\\", "/").begins_with(expected + "/"):
		printerr("FAIL: isolated user directory required")
		quit(2)
		return
	root.unfocusable = true
	root.size = Vector2i(1280, 720)
	if DisplayServer.get_name() != "headless":
		output_dir = OS.get_user_data_dir().path_join("jump-captures")
		DirAccess.make_dir_recursive_absolute(output_dir)
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot", &"sword"]:
		if not InputMap.has_action(action): InputMap.add_action(action)
	var world := Node2D.new()
	root.add_child(world)
	var floor_body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(5000, 40)
	shape.shape = rect
	floor_body.add_child(shape)
	floor_body.position = Vector2(640, 620)
	world.add_child(floor_body)
	var floor_visual := Polygon2D.new()
	floor_visual.polygon = PackedVector2Array([Vector2(-2500,-20),Vector2(2500,-20),Vector2(2500,20),Vector2(-2500,20)])
	floor_visual.color = Color("464b53")
	floor_body.add_child(floor_visual)
	for rate in [60, 30]:
		Engine.physics_ticks_per_second = rate
		var player := CharacterBody2D.new()
		player.set_script(PLAYER)
		player.position = Vector2(640, 598)
		world.add_child(player)
		await tick(8)
		check(player.is_on_floor(), "%dHz actual player settled" % rate)
		var start_y := player.position.y
		Input.action_press("jump")
		await tick(1)
		Input.action_release("jump")
		check(player.position.y < start_y and player.velocity.y < -500, "%dHz jump has immediate upward impulse" % rate)
		check(player.hero_rig.sprite.animation == &"jump" and player.hero_rig.sprite.frame == 2,
			"%dHz takeoff starts on the push-off pose" % rate)
		var seen := {"airborne": {}, "land": {}}
		var landed := false
		var last_pose: int = 2
		var ordered: bool = true
		for index in range(rate * 3):
			var actor: Node = player.hero_rig
			var state := String(actor.motion_state)
			var frame: int = actor.sprite.frame
			if state != "idle":
				ordered = ordered and actor.sprite.animation == &"jump" and frame >= last_pose and frame <= last_pose + 1
				last_pose = frame
			traces.append({"hz":rate,"tick":index,"state":state,"frame":frame,"y":player.position.y,"vy":player.velocity.y})
			if seen.has(state): seen[state][frame] = true
			if player.is_on_floor(): landed = true
			if not output_dir.is_empty() and state in ["airborne", "land"]:
				var key := "%d-%s-%02d" % [rate,state,frame]
				if not captures.has(key):
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(output_dir.path_join(key + ".png"))
					captures[key] = true
			if landed and state == "idle": break
			await tick(1)
		print("TRACE hz=",rate," apex=",seen.airborne.keys()," land=",seen.land.keys())
		check(landed and player.jumps_used == 0, "%dHz lands and restores jump count" % rate)
		check(has_frames(seen.airborne, range(5,8)), "%dHz apex displays authored frames 5 through 7" % rate)
		check(has_frames(seen.land, range(11,16)), "%dHz landing displays authored frames 11 through 15" % rate)
		check(ordered and last_pose == 15 and player.hero_rig.sprite.animation == &"idle",
			"%dHz jump keeps poses 2 through 15 in order before returning to idle" % rate)
		Input.action_press("jump")
		await tick(1)
		Input.action_release("jump")
		await tick(8)
		Input.action_press("jump")
		await tick(1)
		Input.action_release("jump")
		check(player.jumps_used == 2 and player.velocity.y < -500 and player.hero_rig.motion_state == &"rise", "%dHz double jump restarts rise immediately" % rate)
		check(player.hero_rig.sprite.animation == &"jump" and player.hero_rig.sprite.frame == 3,
			"%dHz air jump skips the grounded push-off" % rate)
		var frozen_frame: int = player.hero_rig.sprite.frame
		var frozen_y := player.position.y
		player.controls_frozen = true
		await tick(4)
		check(player.hero_rig.sprite.frame == frozen_frame and is_equal_approx(player.position.y, frozen_y), "%dHz pause freezes body and animation" % rate)
		player.controls_frozen = false
		for index in range(rate * 3):
			await tick(1)
			if player.is_on_floor(): break
		Input.action_press("move_right")
		Input.action_press("jump")
		await tick(1)
		Input.action_release("jump")
		Input.action_release("move_right")
		check(player.velocity.y < -500 and player.velocity.x > 300 and player.hero_rig.motion_state == &"rise", "%dHz landing recovery never delays run or new jump" % rate)
		check(player.hero_rig.sprite.animation == &"jump" and player.hero_rig.sprite.frame == 2,
			"%dHz a jump during recovery replaces the landing pose on that tick" % rate)
		player.queue_free()
		await tick(2)
	Engine.physics_ticks_per_second = 60
	var file := FileAccess.open("user://jump-playback-trace.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(traces,"  "))
	file.close()
	world.queue_free()
	await tick(2)
	quit(1 if failures else 0)

func has_frames(seen: Dictionary, expected: Array) -> bool:
	for frame in expected:
		if not seen.has(frame): return false
	return true

func tick(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func check(condition: bool, message: String) -> void:
	if condition: print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
