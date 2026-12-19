extends SceneTree
## P22 acceptance matrix for the F8 gait audition (stride_study.gd).
## Real player at 30/60 Hz: 390 hold, 520 double tap, 820 dash into 650 sprint, both
## headings, turns, F8 toggles and hide conditions. A 26.57 degree downhill sprint and a
## distance-driven sweep locate the speed at which study samples start to drop.
const PLAYER := preload("res://player.gd")
const ACTOR := preload("res://character/visual_v2/hero_actor_v2.gd")
const STUDY := preload("res://character/visual_v2/stride_study.gd")
const WORLD_SCALE: float = 72.0 / 410.0
const SWEEP_SPEEDS: Array[float] = [390.0, 520.0, 650.0, 680.0, 726.0, 820.0, 920.0, 1056.0, 1300.0, 1400.0]

var failures := 0
var report := {"scenarios": [], "f8": [], "slope": [], "sweep": [], "failures": []}

class Probe extends Node:
	var player: CharacterBody2D
	var rows: Array[Dictionary] = []
	var last_physics: int = -1

	func _init() -> void:
		process_priority = 1 << 20

	func _process(_delta: float) -> void:
		if not is_instance_valid(player):
			return
		var tick: int = Engine.get_physics_frames()
		if tick == last_physics:
			return
		var gap: int = 1 if last_physics < 0 else tick - last_physics
		last_physics = tick
		rows.append(Probe.capture(player.hero_rig, gap))

	static func capture(rig: Node2D, gap: int) -> Dictionary:
		var study: Sprite2D = rig.get_node("StrideStudy")
		var visual: Node2D = rig.get_parent()
		var host = visual.get_parent()
		var row := {
			"phys": Engine.get_physics_frames(), "gap": gap,
			"x": snappedf(host.global_position.x, 0.001),
			"vx": snappedf(host.velocity.x, 0.001) if host is CharacterBody2D else 0.0,
			"facing": 1 if visual.scale.x < 0.0 else -1,
			"state": String(rig.motion_state), "anim": String(rig.sprite.animation),
			"frame": rig.sprite.frame, "grounded": rig._grounded, "action": String(rig._action),
			"enabled": study.enabled, "study": study.visible, "old": rig.sprite.visible,
			"sample": study.sample, "heading": study.heading,
			"atlas": "right" if study.texture == STUDY.POS else ("left" if study.texture == STUDY.NEG else ""),
		}
		if study.visible and study.sample >= 0:
			var right: bool = study.texture == STUDY.POS
			var anchor: Array = (STUDY.RIGHT if right else STUDY.LEFT)[study.sample]
			var xf: Transform2D = study.get_global_transform()
			var foot: Vector2 = xf * (Vector2(float(anchor[0]), float(anchor[1])) - study.region_rect.position)
			var factor: float = 410.0 / (395.0 if right else 408.0)
			var expected: Vector2 = host.global_position + Vector2(0.0, -float(anchor[2]) * factor * WORLD_SCALE)
			row["foot_dx"] = foot.x - expected.x
			row["foot_dy"] = foot.y - expected.y
			row["world_xx"] = xf.x.x
			row["px_world"] = xf.y.length()
		return row

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot", &"sword", &"sprint"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var floor_body := _body(PackedVector2Array([Vector2(-20000, 0), Vector2(20000, 0), Vector2(20000, 40), Vector2(-20000, 40)]))
	var slope_body := _body(PackedVector2Array([Vector2(46000, 0), Vector2(50000, 0), Vector2(56000, 3000),
		Vector2(64000, 3000), Vector2(64000, 3400), Vector2(46000, 3400)]))
	for rate: int in [30, 60]:
		for direction: int in [1, -1]:
			var side := "右" if direction > 0 else "左"
			await _drive(rate, "390 " + side, direction, "390", 2.4)
			await _drive(rate, "520 " + side, direction, "520", 2.0)
			await _drive(rate, "820>650 " + side, direction, "820>650", 2.6)
		await _drive(rate, "转身 390 右>左>右", 1, "390", 3.0, [1.2, 2.4])
		await _drive(rate, "转身 820>650 左>右", -1, "820>650", 2.4, [1.2])
		await _f8_flow(rate)
		await _slope(rate)
	floor_body.free()
	slope_body.free()
	_sweep()
	report["failure_count"] = failures
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.substr(6)
	if out != "":
		var file := FileAccess.open(out, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print("STRIDE_STUDY_MATRIX failures=", failures)
	quit(1 if failures else 0)

func _body(points: PackedVector2Array) -> StaticBody2D:
	var body := StaticBody2D.new()
	var polygon := CollisionPolygon2D.new()
	polygon.polygon = points
	body.add_child(polygon)
	root.add_child(body)
	return body

func _new_player(at: Vector2) -> CharacterBody2D:
	var player := CharacterBody2D.new()
	player.set_script(PLAYER)
	player.position = at
	root.add_child(player)
	return player

func _release_all() -> void:
	for action in [&"move_left", &"move_right", &"move_down", &"jump", &"interact", &"shoot", &"sword", &"sprint"]:
		Input.action_release(action)

func _f8(pressed: bool = true, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F8
	event.physical_keycode = KEY_F8
	event.pressed = pressed
	event.echo = echo
	root.push_input(event)

func _start_tier(rate: int, move: StringName, tier: String) -> void:
	match tier:
		"390":
			Input.action_press(move)
		"520":
			Input.action_press(move)
			await _ticks(1)
			Input.action_release(move)
			await _ticks(1)
			Input.action_press(move)
		"820>650":
			Input.action_press(move)
			await _ticks(roundi(0.3 * rate))
			Input.action_press(&"sprint")

func _drive(rate: int, label: String, direction: int, tier: String, seconds: float, turns: Array = []) -> void:
	Engine.physics_ticks_per_second = rate
	_release_all()
	var player := _new_player(Vector2(0.0, -2.0))
	await _ticks(6)
	_f8()
	var probe := Probe.new()
	probe.player = player
	root.add_child(probe)
	var move: StringName = &"move_right" if direction > 0 else &"move_left"
	await _start_tier(rate, move, tier)
	var turn_ticks: Array[int] = []
	for at in turns:
		turn_ticks.append(roundi(float(at) * rate))
	for index in roundi(seconds * rate):
		if turn_ticks.has(index):
			Input.action_release(move)
			move = &"move_left" if move == &"move_right" else &"move_right"
			Input.action_press(move)
		await _ticks(1)
	_release_all()
	probe.player = null
	var rows: Array[Dictionary] = probe.rows
	probe.queue_free()
	player.queue_free()
	await _ticks(2)
	var name := "%dHz %s" % [rate, label]
	var stats := _evaluate(name, rows)
	_common_checks(name, stats)
	var tier_speed: int = {"390": 390, "520": 520, "820>650": 650}[tier]
	check(int(stats.speeds.get(str(tier_speed), 0)) >= rate, name + " reaches the %d tier for at least one second" % tier_speed)
	if tier == "820>650":
		check(int(stats.speeds.get("820", 0)) >= roundi(0.15 * rate) - 1, name + " includes the 820 dash burst")
	var headings: Array = [direction] if turns.is_empty() else [1, -1]
	for heading: int in headings:
		var seen: Array = stats.seen_right if heading > 0 else stats.seen_left
		check(seen.size() == 8, name + " shows all eight %s samples" % ("right" if heading > 0 else "left"))
	if not turns.is_empty():
		check(int(stats.turns) == turns.size(), name + " switches atlas on every turn without hiding")
	report.scenarios.append(stats)

func _common_checks(name: String, stats: Dictionary) -> void:
	check(int(stats.stalls) == 0, name + " renders after every physics tick")
	check(int(stats.visibility_errors) == 0, name + " shows the study exactly in grounded run without action")
	check(int(stats.double_draw) == 0 and int(stats.blank) == 0, name + " never draws both or neither figure")
	check(int(stats.sample_errors) == 0, name + " maps every rig frame pair to its sample")
	check(int(stats.atlas_errors) == 0 and int(stats.mirrored) == 0, name + " uses the facing atlas unmirrored")
	check(float(stats.foot_max) < 0.01, name + " keeps the anchored sole on the body origin")
	check(stats.skips.is_empty(), name + " never skips a study sample")

func _evaluate(name: String, rows: Array[Dictionary]) -> Dictionary:
	var stats := {"name": name, "rows": rows.size(), "shown": 0, "stalls": 0, "visibility_errors": 0,
		"double_draw": 0, "blank": 0, "sample_errors": 0, "atlas_errors": 0, "mirrored": 0,
		"foot_max": 0.0, "skips": [], "frame_jumps": [], "turns": 0, "seen_right": [], "seen_left": [],
		"speeds": {}, "px_world": {}, "sequence": []}
	var previous: Dictionary = {}
	for row in rows:
		if int(row.gap) != 1:
			stats.stalls += 1
		var want: bool = row.enabled and row.anim == "run" and row.state == "run" and row.grounded and row.action == ""
		if bool(row.study) != want:
			stats.visibility_errors += 1
		if row.study and row.old:
			stats.double_draw += 1
		if not row.study and not row.old:
			stats.blank += 1
		var speed_key := str(roundi(absf(float(row.vx))))
		stats.speeds[speed_key] = int(stats.speeds.get(speed_key, 0)) + 1
		if not previous.is_empty() and previous.anim == row.anim and (row.anim == "run" or row.anim == "walk"):
			if posmod(int(row.frame) - int(previous.frame), 16) > 1:
				stats.frame_jumps.append([row.phys, previous.frame, row.frame])
		if row.study:
			stats.shown += 1
			if int(row.sample) != mini(7, int(row.frame) / 2):
				stats.sample_errors += 1
			if row.atlas != ("right" if int(row.facing) > 0 else "left") or int(row.heading) != int(row.facing):
				stats.atlas_errors += 1
			if float(row.world_xx) <= 0.0:
				stats.mirrored += 1
			stats.foot_max = maxf(float(stats.foot_max), Vector2(float(row.foot_dx), float(row.foot_dy)).length())
			stats.px_world[row.atlas] = snappedf(float(row.px_world), 0.00001)
			var seen: Array = stats.seen_right if int(row.facing) > 0 else stats.seen_left
			if not seen.has(int(row.sample)):
				seen.append(int(row.sample))
			if previous.is_empty() or not previous.study or previous.sample != row.sample or previous.heading != row.heading:
				stats.sequence.append(("R" if int(row.heading) > 0 else "L") + str(row.sample))
			if not previous.is_empty() and previous.study:
				if int(previous.heading) != int(row.heading):
					stats.turns += 1
				if posmod(int(row.sample) - int(previous.sample), 8) > 1:
					stats.skips.append([row.phys, previous.sample, row.sample, previous.frame, row.frame])
		previous = row
	stats.seen_right.sort()
	stats.seen_left.sort()
	return stats

func _f8_flow(rate: int) -> void:
	Engine.physics_ticks_per_second = rate
	_release_all()
	var result := {"rate": rate}
	var player := _new_player(Vector2(0.0, -2.0))
	await _ticks(6)
	var rig: Node2D = player.hero_rig
	var study: Sprite2D = rig.get_node("StrideStudy")
	var probe := Probe.new()
	probe.player = player
	root.add_child(probe)
	Input.action_press(&"move_right")
	await _ticks(roundi(0.5 * rate))
	result.default_off_running = not study.enabled and not study.visible and rig.sprite.visible and rig.motion_state == &"run"
	_f8()
	result.on_same_frame = study.enabled and study.visible and not rig.sprite.visible
	_f8(true, true)
	result.echo_ignored = study.enabled
	_f8(false)
	result.release_ignored = study.enabled
	await _ticks(roundi(0.5 * rate))
	result.on_keeps_running = study.visible and not rig.sprite.visible
	_f8()
	result.off_same_frame = not study.enabled and not study.visible and rig.sprite.visible
	await _ticks(roundi(0.3 * rate))
	result.off_stays_original = not study.visible and rig.sprite.visible
	_f8()
	Input.action_release(&"move_right")
	await _ticks(roundi(0.4 * rate))
	result.idle_hidden = study.enabled and rig.motion_state == &"idle" and not study.visible and rig.sprite.visible
	Input.action_press(&"move_right")
	var ticks_to_show := -1
	for index in rate:
		await _ticks(1)
		if study.visible:
			ticks_to_show = index + 1
			break
	result.start_ticks_to_show = ticks_to_show
	await _ticks(roundi(0.3 * rate))
	Input.action_press(&"jump")
	await _ticks(1)
	Input.action_release(&"jump")
	var air_ticks := 0
	var air_hidden := true
	for index in rate * 2:
		if not player.is_on_floor():
			air_ticks += 1
			air_hidden = air_hidden and not study.visible and rig.sprite.visible
		elif rig.motion_state == &"run":
			break
		await _ticks(1)
	result.jump_hidden = air_ticks > 0 and air_hidden
	result.after_landing_shown = rig.motion_state == &"run" and study.visible and not rig.sprite.visible
	var played: bool = rig.play_action(&"shoot")
	result.action_hidden_same_frame = played and not study.visible and rig.sprite.visible
	var waited := 0
	while rig._action != &"" and waited < rate * 2:
		await _ticks(1)
		waited += 1
	result.after_action_shown = rig.motion_state == &"run" and study.visible and not rig.sprite.visible
	player.reset_air_jumps()
	result.respawn_hidden_keeps_toggle = study.enabled and not study.visible and rig.sprite.visible
	await _ticks(roundi(0.3 * rate))
	result.respawn_resumes = study.visible and rig.motion_state == &"run"
	_release_all()
	probe.player = null
	var rows: Array[Dictionary] = probe.rows
	probe.queue_free()
	player.queue_free()
	await _ticks(2)
	var fresh := _new_player(Vector2(0.0, -2.0))
	await _ticks(3)
	result.new_player_starts_off = not fresh.hero_rig.get_node("StrideStudy").enabled
	fresh.queue_free()
	await _ticks(2)
	var name := "%dHz F8 切换" % rate
	for key in result.keys():
		if key != "rate" and key != "start_ticks_to_show":
			check(bool(result[key]), name + " " + String(key))
	check(ticks_to_show == 1, name + " shows on the first grounded run tick")
	var stats := _evaluate(name, rows)
	check(int(stats.visibility_errors) == 0 and int(stats.double_draw) == 0 and int(stats.blank) == 0,
		name + " keeps exactly one figure through toggles, jump, action and respawn")
	check(stats.skips.is_empty() and int(stats.sample_errors) == 0, name + " keeps sample order after every re-entry")
	result.stats = stats
	report.f8.append(result)

func _slope(rate: int) -> void:
	Engine.physics_ticks_per_second = rate
	_release_all()
	var player := _new_player(Vector2(48400.0, -2.0))
	await _ticks(6)
	_f8()
	await _start_tier(rate, &"move_right", "820>650")
	while player.global_position.x < 50000.0:
		await _ticks(1)
	var probe := Probe.new()
	probe.player = player
	root.add_child(probe)
	while player.global_position.x < 55500.0:
		await _ticks(1)
	_release_all()
	probe.player = null
	var rows: Array[Dictionary] = probe.rows
	probe.queue_free()
	player.queue_free()
	await _ticks(2)
	var name := "%dHz 26.57° 下坡 650 冲刺" % rate
	var stats := _evaluate(name, rows)
	var grounded := 0
	for row in rows:
		if row.grounded and row.state == "run":
			grounded += 1
	stats["grounded_run_share"] = snappedf(float(grounded) / maxf(1.0, rows.size()), 0.001)
	check(float(stats.grounded_run_share) > 0.95, name + " stays in grounded run on the slope")
	_common_checks(name, stats)
	report.slope.append(stats)

func _sweep() -> void:
	for rate: int in [30, 60]:
		for speed: float in SWEEP_SPEEDS:
			var host := Node2D.new()
			root.add_child(host)
			var visual := Node2D.new()
			visual.scale = Vector2(-WORLD_SCALE, WORLD_SCALE)
			host.add_child(visual)
			var actor: Node2D = ACTOR.new()
			visual.add_child(actor)
			var study: Sprite2D = actor.get_node("StrideStudy")
			study.enabled = true
			var tick: float = 1.0 / rate
			var frame_jumps := 0
			var sample_skips := 0
			var first_skip := -1.0
			var hidden := 0
			var previous_frame := -1
			var previous_sample := -1
			for index in roundi(8.0 * rate):
				actor.update_motion(true, speed, 0.0, false, tick, &"", speed * tick)
				study.refresh()
				if not study.visible:
					hidden += 1
				if previous_frame >= 0 and posmod(actor.sprite.frame - previous_frame, 16) > 1:
					frame_jumps += 1
				if previous_sample >= 0 and posmod(study.sample - previous_sample, 8) > 1:
					sample_skips += 1
					if first_skip < 0.0:
						first_skip = snappedf((index + 1) * tick, 0.001)
				previous_frame = actor.sprite.frame
				previous_sample = study.sample
			host.free()
			report.sweep.append({"rate": rate, "speed": speed, "travel_per_tick": snappedf(speed * tick, 0.01),
				"frame_jumps": frame_jumps, "sample_skips": sample_skips, "first_skip_s": first_skip, "hidden": hidden})
			check(hidden == 0, "%dHz sweep %.0f keeps the study visible" % [rate, speed])
			if speed <= 1300.0:
				check(sample_skips == 0, "%dHz sustained %.0f travel/s never skips a study sample" % [rate, speed])

func _ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		report.failures.append(message)
		printerr("FAIL: ", message)
