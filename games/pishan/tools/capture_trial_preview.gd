extends SceneTree

const MAP_SCENE := preload("res://maps/painted_map.tscn")
const OUTPUT_DIR := "res://generatedpreviews/trial-preview/"

var failures := 0
var map: Node2D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A GUI renderer is required for trial preview captures")
		quit(1)
		return
	root.size = Vector2i(1280, 720)
	var absolute_output := ProjectSettings.globalize_path(OUTPUT_DIR)
	DirAccess.make_dir_recursive_absolute(absolute_output)
	map = MAP_SCENE.instantiate()
	root.add_child(map)
	await _settle(24)
	_check(not map.trial._hud.visible and not map.trial_active, "trial HUD hidden on the ordinary map")
	await _capture("01-map-idle.png")
	map.has_bow = true
	map.player.can_shoot = true
	map.enter_trial()
	await _settle(8)
	_check(map.trial_active and map.trial._hud.visible, "trial HUD visible after entering the room")
	await _capture("02-trial-active.png")
	for hit_index in 5:
		map.trial.guardian.hit()
	await _settle(4)
	_check(map.trial.trial_won and map.world_state.get("shortcut_open", false), "clear preview has a destroyed guardian and open shortcut")
	await _capture("03-trial-cleared.png")
	print("TRIAL_PREVIEW failures=%d output=%s" % [failures, absolute_output])
	quit(1 if failures else 0)

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		failures += 1
		printerr("Could not read rendered viewport for %s" % file_name)
		return
	var target := ProjectSettings.globalize_path(OUTPUT_DIR + file_name)
	var error := image.save_png(target)
	if error != OK:
		failures += 1
		printerr("Could not save %s (error %d)" % [target, error])
	else:
		print("CAPTURE %s" % target)

func _settle(count: int) -> void:
	for frame_index in count:
		await physics_frame
		await process_frame

func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
