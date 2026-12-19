extends SceneTree

const MAIN_SCENE := preload("res://main.tscn")
const OUTPUT_DIR := "res://generatedpreviews/art-oct02"
const OUTPUT_SIZE := Vector2i(960, 540)

var failures := 0
var report_lines: Array[String] = []
var failure_messages: Array[String] = []


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var scene := MAIN_SCENE.instantiate() as Node2D
	if scene == null or scene.get_script() == null:
		printerr("FAIL: main scene failed to instantiate")
		quit(1)
		return
	root.add_child(scene)
	var player := scene.get("player") as CharacterBody2D
	var camera := player.get_node_or_null("Camera2D") as Camera2D if player != null else null
	if player == null or camera == null:
		printerr("FAIL: player camera is unavailable")
		quit(1)
		return
	camera.position_smoothing_enabled = false
	camera.reset_smoothing()
	await _settle(24)
	if not player.is_on_floor():
		for frame in 60:
			await _settle(1)
			if player.is_on_floor():
				break
	_check(player.is_on_floor() and _standing_on_group(player, "solid_terrain"),
			"start view has settled onto solid terrain")
	_force_keyboard_prompt()
	await _settle(3)
	await _capture_view("controls_help", player, "solid_terrain")
	# Capture ordinary play after the timed tutorial and opening notice have faded.
	scene.set("_help_remaining", 0.0)
	scene.set("_dialogue_remaining", 0.0)
	await _settle(2)
	await _capture_view("start", player, "solid_terrain")

	# The overview/menu captures are the actual runtime overlays.
	scene.set("map_open", true)
	scene.get("map_panel").visible = true
	player.set("controls_frozen", true)
	await _settle(2)
	await _capture_view("overview", player, "solid_terrain")
	scene.set("map_open", false)
	scene.get("map_panel").visible = false
	player.set("controls_frozen", false)
	scene.get("controls")._open_menu()
	await _settle(2)
	await _capture_view("settings", player, "solid_terrain")
	scene.get("controls")._close_menu()

	var routes: Array = scene.get("main_route_platforms")
	var geometry: Dictionary = scene.get("geometry_data")
	var rooms: Array = geometry.get("rooms", [])
	var route_targets := [
		{"name":"central_cave", "target":Vector2(3820.0, -1166.0), "region":"mountain"},
		{"name":"east_loop", "target":Vector2(8850.0, -440.0), "region":"mountain"},
		{"name":"underworld", "target":Vector2(4990.0, 1940.0), "region":"underworld"},
	]
	for target_data in route_targets:
		var point := _closest_floor_point(rooms, target_data.region, target_data.target)
		if point.distance_to(target_data.target) > 340.0:
			_fail("%s has no verified floor close to preview target; nearest=%s" % [target_data.name, point])
			continue
		scene.set("active_region", target_data.region)
		scene.set("_location_remaining", 0.0)
		scene.set("_last_location", "")
		player.global_position = Vector2(point.x, point.y - 2.0)
		player.velocity = Vector2.ZERO
		player.reset_air_jumps()
		camera.reset_smoothing()
		await _settle_until_grounded(player, "solid_terrain", 60)
		await _capture_view(target_data.name, player, "solid_terrain")

	var optional_routes: Array = scene.get("exploration_platforms")
	for route_id in ["reed_secret_ledge", "echo_secret_ledge"]:
		var route := _route_by_id(optional_routes, route_id)
		if route.is_empty():
			_fail("%s preview route is missing" % route_id)
			continue
		var points: PackedVector2Array = route.get("points", PackedVector2Array())
		if points.size() < 2:
			_fail("%s preview route has no physical segments" % route_id)
			continue
		var point: Vector2 = points[0].lerp(points[points.size() - 1], 0.5)
		scene.set("active_region", "underworld" if route_id == "echo_secret_ledge" else "mountain")
		player.global_position = point + Vector2(0.0, -2.0)
		player.velocity = Vector2.ZERO
		player.reset_air_jumps()
		camera.reset_smoothing()
		await _settle(8)
		var on_route: bool = player.is_on_floor() and _standing_platform_id(player) == route_id
		_check(on_route, "%s screenshot actor settled on its real one-way platform" % route_id)
		if on_route:
			await _capture_view(route_id, player, route_id)

	var prop_counts: Dictionary = {}
	for accent in scene.get_children():
		if not accent.name.begins_with("PaintedAccent_"):
			continue
		for sprite in accent.get_children():
			if sprite is Sprite2D and sprite.texture != null:
				var path: String = sprite.texture.resource_path
				prop_counts[path] = int(prop_counts.get(path, 0)) + 1
	print("ART_PROP_COUNTS=%s" % JSON.stringify(prop_counts))

	scene.queue_free()
	await _settle(2)
	if failures == 0:
		_write_report()
		print("PASS: floor-validated map and optional-platform previews")
		quit(0)
	else:
		_write_report()
		printerr("FAIL: %d map preview stage(s) failed" % failures)
		quit(1)


func _capture_view(name: String, player: CharacterBody2D, expected_surface: String) -> void:
	await _settle(1)
	var valid_surface := false
	if expected_surface == "solid_terrain":
		valid_surface = player.is_on_floor() and _standing_on_group(player, "solid_terrain")
	else:
		valid_surface = player.is_on_floor() and _standing_platform_id(player) == expected_surface
	if not valid_surface:
		_fail("%s not captured: actor is not on expected surface (%s), pos=%s floor=%s" % [name, expected_surface, player.global_position, player.is_on_floor()])
		return
	var viewport_image := root.get_viewport().get_texture().get_image()
	if viewport_image == null or viewport_image.is_empty():
		_fail("%s viewport image is empty" % name)
		return
	viewport_image.resize(OUTPUT_SIZE.x, OUTPUT_SIZE.y, Image.INTERPOLATE_LANCZOS)
	var output_path := "%s/%s.png" % [OUTPUT_DIR, name]
	var save_error := viewport_image.save_png(ProjectSettings.globalize_path(output_path))
	if save_error != OK:
		_fail("%s PNG save failed with error %d" % [name, save_error])
		return
	print("PREVIEW %s path=%s actor=%s floor=%s surface=%s" % [name, ProjectSettings.globalize_path(output_path), player.global_position, player.is_on_floor(), expected_surface])
	report_lines.append("%s | %s | actor=%s | floor=%s | surface=%s | size=%dx%d | zoom=%s" % [name, ProjectSettings.globalize_path(output_path), player.global_position, player.is_on_floor(), expected_surface, OUTPUT_SIZE.x, OUTPUT_SIZE.y, player.get_node("Camera2D").zoom])


func _closest_floor_point(rooms: Array, region: String, target: Vector2) -> Vector2:
	var nearest := Vector2(INF, INF)
	var distance := INF
	for room in rooms:
		if not room is Dictionary or String(room.get("region", "")) != region:
			continue
		var points: Variant = room.get("floor_points")
		if not points is PackedVector2Array:
			continue
		for index in range(points.size() - 1):
			var candidate := Geometry2D.get_closest_point_to_segment(target, points[index], points[index + 1])
			var candidate_distance := candidate.distance_to(target)
			if candidate_distance < distance:
				nearest = candidate
				distance = candidate_distance
	return nearest


func _route_by_id(routes: Array, route_id: String) -> Dictionary:
	for route in routes:
		if route is Dictionary and String(route.get("id", "")) == route_id:
			return route
	return {}


func _standing_on_group(player: CharacterBody2D, group_name: String) -> bool:
	if not player.is_on_floor():
		return false
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is Node and collider.is_in_group(group_name):
			return true
	return false


func _standing_platform_id(player: CharacterBody2D) -> String:
	if not player.is_on_floor():
		return ""
	for index in range(player.get_slide_collision_count() - 1, -1, -1):
		var collider: Object = player.get_slide_collision(index).get_collider()
		if collider is StaticBody2D and collider.is_in_group("walkable_platforms"):
			return String(collider.get_meta("platform_id", ""))
	return ""


func _force_keyboard_prompt() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_D
	event.physical_keycode = KEY_D
	event.pressed = true
	Input.parse_input_event(event)
	var release := InputEventKey.new()
	release.keycode = KEY_D
	release.physical_keycode = KEY_D
	release.pressed = false
	Input.parse_input_event(release)


func _settle_until_grounded(player: CharacterBody2D, group_name: String, max_frames: int) -> void:
	for frame in max_frames:
		await _settle(1)
		if player.is_on_floor() and _standing_on_group(player, group_name):
			return


func _settle(count: int) -> void:
	for frame in count:
		await physics_frame
		await process_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_fail(message)


func _fail(message: String) -> void:
	failures += 1
	failure_messages.append(message)
	printerr("FAIL: " + message)


func _write_report() -> void:
	var report := FileAccess.open("%s/capture-report.txt" % OUTPUT_DIR, FileAccess.WRITE)
	if report == null:
		printerr("FAIL: unable to write the preview verification report")
		return
	report.store_line("Camera frames rendered in Godot GUI viewport at %dx%d." % [OUTPUT_SIZE.x, OUTPUT_SIZE.y])
	for line in report_lines:
		report.store_line(line)
	for message in failure_messages:
		report.store_line("FAIL: " + message)
	if failure_messages.is_empty():
		report.store_line("PASS: all captures were made with floor=true on the expected surface.")
