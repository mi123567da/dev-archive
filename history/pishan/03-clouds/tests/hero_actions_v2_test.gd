extends SceneTree
const ACTOR := preload("res://character/visual_v2/hero_actor_v2.gd")
var checks := 0
var failures := 0

class DamageSource extends Node:
	signal player_damaged(health: int)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	var actor := ACTOR.new()
	holder.add_child(actor)
	for i in 20:
		actor.update_motion(true, 390.0, 0.0, false, 1.0/60.0)
	var before := actor.locomotion_phase
	actor.update_motion(true, 195.0, 0.0, false, 1.0/60.0)
	check(actor.locomotion_phase > before, "run/walk retains normalized gait phase")
	var frames_seen := {}
	var worst_feet := 0.0
	for speed in [0.0, 195.0, 390.0, -390.0]:
		for i in 120:
			actor.update_motion(true, speed, 0.0, false, 1.0/60.0)
			worst_feet = maxf(worst_feet, feet_error(actor.sprite))
	print("GAIT_SOLE_MAX_PX=", worst_feet)
	check(worst_feet < 1.1, "480 gait samples retain registered support and flight heights")
	var saved_frame := actor.sprite.frame
	var saved_phase := actor.locomotion_phase
	actor.pause_motion()
	await process_frame
	await process_frame
	check(actor.sprite.frame == saved_frame and actor.locomotion_phase == saved_phase, "pause retains exact frame and gait phase without autonomous timers")
	actor.update_motion(false, 390.0, -590.0, false, 1.0/60.0)
	check(actor.motion_state == &"rise" and actor.sprite.frame == 2, "physical upward impulse starts authored push-off")
	actor.update_motion(false, 0.0, 0.0, false, 1.0/60.0)
	check(actor.motion_state == &"airborne", "apex selects airborne")
	actor.update_motion(false, 0.0, 300.0, false, 1.0/60.0)
	check(actor.motion_state == &"fall", "positive vertical velocity selects fall")
	for i in 12:
		actor.update_motion(true, 0.0, 0.0, false, 1.0/60.0)
		if actor.motion_state == &"land": frames_seen[actor.sprite.frame] = true
	check(frames_seen.has(13) and frames_seen.has(14) and frames_seen.has(15), "landing shows all original 13/14/15 recovery poses")
	var action_feet := 0.0
	for clip in [&"shoot", &"sword", &"axe", &"hurt"]:
		actor.reset_motion()
		check(actor.play_action(clip), "%s starts" % clip)
		check(not actor.play_action(clip), "%s repeated event does not restart" % clip)
		var seen := {}
		# Include the entire axe recovery in the pixel measurement.
		for i in 70:
			actor.update_motion(true, 0.0, 0.0, false, 1.0/120.0)
			if actor.sprite.animation == clip:
				seen[actor.sprite.frame] = true
				action_feet = maxf(action_feet, feet_error(actor.sprite))
		check(seen.size() == 4, "%s plays all four poses" % clip)
		check(actor.get("_action") == &"", "%s releases back to locomotion" % clip)
	print("ACTION_SOLE_MAX_PX=", action_feet)
	check(action_feet < 1.1, "all grounded attack/hurt frame bottoms retain root alignment")
	actor.play_action(&"sword")
	check(actor.play_action(&"hurt"), "hurt interrupts sword visual")
	check(not actor.play_action(&"shoot"), "shoot cannot override active hurt")
	actor.update_motion(false, 100.0, -500.0, false, 1.0/60.0)
	actor.reset_motion()
	actor.update_motion(false, 100.0, -500.0, false, 1.0/60.0)
	check(not actor.play_action(&"sword") and not actor.play_action(&"shoot"), "grounded-only art never hides airborne legs")
	actor.update_motion(false, 0.0, 0.0, true, 1.0/60.0)
	check(actor.motion_state == &"wall" and actor.sprite.animation == &"wall", "wall contact uses NEW palm-and-knee art")
	actor.update_motion(false, 0.0, 140.0, true, 0.1)
	actor.update_motion(false, 0.0, 140.0, true, 0.01)
	check(actor.sprite.frame == 2, "wall slide chooses lowered-leg pose")
	actor.update_motion(false, -200.0, -590.0, false, 1.0/60.0)
	check(actor.motion_state == &"rise" and actor.sprite.animation == &"jump", "wall push-off returns to real rise phase")
	actor.reset_motion()
	var source := DamageSource.new()
	root.add_child(source)
	actor.bind_damage_source(source)
	actor.bind_damage_source(source)
	source.player_damaged.emit(2)
	check(actor.sprite.animation == &"hurt", "existing damage signal starts hurt via idempotent binding")
	await check_turns()
	actor.reset_motion()
	check(actor.sprite.animation == &"idle" and actor.get("_action") == &"", "teleport/reset clears transient visual state")
	source.free()
	holder.free()
	print("HERO_ACTIONS_V2_COUNTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func check_turns() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(512, 512)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	var background := ColorRect.new()
	background.size = Vector2(viewport.size)
	viewport.add_child(background)
	var holder := Node2D.new()
	# Register the 512px stride portraits at native size for pixel comparison.
	holder.position = Vector2(256, 482)
	viewport.add_child(holder)
	var actor := ACTOR.new()
	holder.add_child(actor)
	var graphics := DisplayServer.get_name() != "headless"
	if not graphics:
		print("SKIP: turn pixels require a graphical Godot run (omit --headless)")
	for clip in [&"walk", &"run"]:
		var speed := 195.0 if clip == &"walk" else 390.0
		var duration: float = ACTOR.WALK_SECONDS if clip == &"walk" else ACTOR.RUN_SECONDS
		for facing in [-1, 1]:
			var label := "%s turn to %s" % [clip, "left" if facing < 0 else "right"]
			actor.reset_motion()
			# Match the player's signed parent scale. The authored art faces left.
			holder.scale.x = facing
			# Approach the frame 4 → 5 boundary so the turn crosses it in one 60 Hz tick.
			var lead_in := 0.345 if clip == &"walk" else 0.302
			for i in 18:
				actor.update_motion(true, -facing * speed, 0.0, false, lead_in / 18.0)
			check(actor.sprite.animation == clip and actor.sprite.frame == 4, label + " starts from established stride")
			var phase := actor.locomotion_phase
			var tick := 1.0 / 60.0
			holder.scale.x = -facing
			actor.update_motion(true, facing * speed, 0.0, false, tick)
			check(is_equal_approx(actor.locomotion_phase, fmod(phase + tick / duration, 1.0)), label + " advances phase without reset")
			check(actor.sprite.is_visible_in_tree() and actor.sprite.animation == clip and actor.sprite.frame == 5,
				label + " immediately displays the next stride frame")
			check(signf(actor.sprite.global_transform.x.x) == -facing and not actor.sprite.flip_h,
				label + " faces the new direction on the first tick")
			if graphics:
				var dark := await capture_turn(viewport, background, Color.BLACK)
				var light := await capture_turn(viewport, background, Color.WHITE)
				var expected := actor.sprite.sprite_frames.get_frame_texture(clip, 5).get_image()
				check_turn_pixels(dark, light, expected, facing > 0, label)
	viewport.free()

func capture_turn(viewport: SubViewport, background: ColorRect, color: Color) -> Image:
	background.color = color
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func check_turn_pixels(dark: Image, light: Image, expected: Image, mirrored: bool, label: String) -> void:
	if dark == null or light == null or dark.get_size() != expected.get_size() or light.get_size() != expected.get_size():
		check(false, label + " has both framebuffer captures at authored size")
		return
	var opaque := 0
	var clear := 0
	var facing_witnesses := 0
	var opaque_errors := 0
	var clear_errors := 0
	var edge_errors := 0
	var tolerance := 2.0 / 255.0
	for y in expected.get_height():
		for x in expected.get_width():
			var opposite_x := expected.get_width() - 1 - x
			var alpha := expected.get_pixel(opposite_x if mirrored else x, y).a
			var opposite_alpha := expected.get_pixel(x if mirrored else opposite_x, y).a
			var a := dark.get_pixel(x, y)
			var b := light.get_pixel(x, y)
			# Changing only the background directly measures its contribution to the rendered pose.
			var contribution := Vector3(b.r - a.r, b.g - a.g, b.b - a.b)
			var error := (contribution - Vector3.ONE * (1.0 - alpha)).abs()
			var mismatch := maxf(error.x, maxf(error.y, error.z)) > tolerance
			if alpha == 1.0:
				opaque += 1
				if opposite_alpha == 0.0:
					facing_witnesses += 1
				opaque_errors += int(mismatch)
			elif alpha == 0.0:
				clear += 1
				clear_errors += int(mismatch)
			else:
				edge_errors += int(mismatch)
	check(opaque > 0 and opaque_errors == 0, "%s opaque body blocks background (%d/%d mismatches)" % [label, opaque_errors, opaque])
	check(clear > 0 and facing_witnesses > 0 and clear_errors == 0 and edge_errors == 0,
		"%s renders a single correctly mirrored silhouette (%d clear and %d edge mismatches)" % [label, clear_errors, edge_errors])

func feet_error(sprite: AnimatedSprite2D) -> float:
	var image := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame).get_image()
	var used := image.get_used_rect()
	# The repaint registers the silhouette above 18/255. The last pose of
	# each run half-stride is painted 16 source pixels above support height.
	var clearance := 16 if sprite.animation == &"run" and sprite.frame in [7, 15] else 0
	for y in range(used.end.y - 1, used.position.y - 1, -1):
		for x in range(used.position.x, used.end.x):
			if image.get_pixel(x, y).a8 > 18:
				return absf(sprite.position.y + y + 1 + clearance)
	return INF

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: print("PASS: ", label)
	else:
		failures += 1
		printerr("FAIL: ", label)
