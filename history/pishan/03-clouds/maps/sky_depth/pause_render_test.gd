extends SceneTree
## Run with a real renderer: godot --path . --fixed-fps 60 --resolution 480x270 --script res://maps/sky_depth/pause_render_test.gd

const SKY_MASK := 1 << 19
var session: Node2D
var map: Node2D
var art: Node2D
var failures := 0
var save_path := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	session = load(String(ProjectSettings.get_setting("application/run/main_scene"))).instantiate()
	save_path = "user://sky_pause_%s_%s.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	session.save_path = save_path
	root.add_child(session)
	map = session.map
	await _frames(2)
	art = map.hd_art._renderer
	_check(session.page == "title" and map.player.controls_frozen, "title starts paused")
	var title_phase: float = _metrics().time
	await _frames(4)
	_check(is_equal_approx(_metrics().time, title_phase), "title holds sky phase")
	session._start_new()
	await _frames(4)
	# Hold a safe gameplay position so camera-independent shader changes can be measured.
	map.player.set_physics_process(false)
	map.player.velocity = Vector2.ZERO
	map.camera.reset_smoothing()
	await _frames(36)
	# Cull all canvas items except the actual sky quads for pixel readback. The
	# original camera, production materials and input handlers remain active.
	var depth: Node2D = art.get_node("SkyDepth")
	var ancestor: Node = depth
	while ancestor is CanvasItem:
		ancestor.visibility_layer |= SKY_MASK
		ancestor = ancestor.get_parent()
	for quad: ColorRect in depth.get_children():
		quad.visibility_layer |= SKY_MASK
	root.canvas_cull_mask = SKY_MASK
	for entry: Array in [[KEY_TAB, "journey"], [KEY_M, "map"], [KEY_ESCAPE, "settings"]]:
		await _check_fixed_camera(entry[0], entry[1])
	await _check_moving_camera()
	DirAccess.remove_absolute(save_path)
	DirAccess.remove_absolute(save_path + ".bak")
	print("sky pause render failures: ", failures)
	quit(int(failures > 0))

func _check_fixed_camera(key: Key, page: String) -> void:
	var live := await _sample(1)
	_key(key)
	var held := await _sample(1)
	var held_later := await _sample(17)
	var held_last := await _sample(18)
	_check(session.page == page and map.player.controls_frozen, page + " pauses through real input")
	var a := _pixel_delta(live.image, held.image)
	var b := _pixel_delta(held.image, held_later.image)
	var c := _pixel_delta(held.image, held_last.image)
	_check(a == 0 and b == 0 and c == 0 and held_last.phase == live.phase, page + " holds the exact last live sky frame")
	_key(key)
	var first := await _sample(1)
	var resumed := await _sample(17)
	var last := await _sample(18)
	var d := _pixel_delta(held_last.image, first.image)
	var e := _pixel_delta(first.image, resumed.image)
	var f := _pixel_delta(resumed.image, last.image)
	_check(session.page == "game" and not map.player.controls_frozen, page + " resumes through real input")
	_check(first.phase > held_last.phase and first.phase - held_last.phase <= 0.017 and last.phase > first.phase and e > 0 and f > 0, page + " resumes on a normal phase step and keeps animating")
	for frame: Dictionary in [held, held_later, held_last, first, resumed, last]:
		_check(frame.center.is_equal_approx(live.center), page + " uses one fixed camera throughout")
	print("%s center=%s phase=%s changed_pixels=%s size=%s (live→held1, held1→held18, held1→held36, held36→live1, live1→live18, live18→live36)" % [page, live.center, [live.phase, held.phase, held_later.phase, held_last.phase, first.phase, resumed.phase, last.phase], [a, b, c, d, e, f], live.image.get_size()])

func _check_moving_camera() -> void:
	# Give the production camera a new follow target, then pause during smoothing.
	map.player.position.x += 180.0
	var moving := await _sample(3)
	_key(KEY_TAB)
	var held := await _sample(1)
	var later := await _sample(24)
	_check(held.center.is_equal_approx(moving.center) and later.center.is_equal_approx(held.center), "pending camera smoothing freezes with the menu")
	_key(KEY_TAB)
	var first := await _sample(1)
	var later_live := await _sample(8)
	var first_step: float = first.center.x - later.center.x
	_check(first_step > 0.0 and first_step < 30.0 and later_live.center.x > first.center.x, "camera resumes smoothly from the held position")
	_check(first.center.is_equal_approx(first.sky_center) and later_live.center.is_equal_approx(later_live.sky_center), "sky samples the rendered camera on the same resumed frames")
	print("moving camera x=%s sky x=%s (live, held1, held25, live1, live9)" % [[moving.center.x, held.center.x, later.center.x, first.center.x, later_live.center.x], [moving.sky_center.x, held.sky_center.x, later.sky_center.x, first.sky_center.x, later_live.sky_center.x]])

func _sample(count: int) -> Dictionary:
	await _frames(count)
	await RenderingServer.frame_post_draw
	var metrics := _metrics()
	return {"image": root.get_texture().get_image(), "phase": metrics.time, "center": map.camera.get_screen_center_position(), "sky_center": art.to_global(metrics.center)}

func _frames(count: int) -> void:
	for i in count:
		await process_frame

func _metrics() -> Dictionary:
	return art.get_sky_depth_metrics()

func _key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()

func _pixel_delta(a: Image, b: Image) -> int:
	var left := a.get_data()
	var right := b.get_data()
	var channels := 4 if a.get_format() == Image.FORMAT_RGBA8 else 3
	var changed := 0
	for i in range(0, left.size(), channels):
		for channel in channels:
			if left[i + channel] != right[i + channel]:
				changed += 1
				break
	return changed

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
