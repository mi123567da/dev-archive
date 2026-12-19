extends SceneTree
## Every traversal after the initial spawn uses the existing player's real input.
const SCENE := preload("res://story/chapter_v2/forge_rescue.tscn")
var chapter: Node2D
var checks := 0
var failures := 0
var _walking_distance := 0.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	chapter = SCENE.instantiate()
	chapter.save_path = "res://story/chapter_v2/.local/playthrough.json"
	root.add_child(chapter)
	chapter._new_game()
	await _frames(6)
	_check(chapter.player.is_on_floor(), "normal spawn stands on chapter floor")
	await _capture("01-entry")
	await _walk(430)
	chapter.player.bullet_fired.connect(func(bullet):
		print("ARROW_SPAWN pos=%s direction=%d player=%s" % [bullet.position, bullet.direction, chapter.player.position])
		bullet.body_entered.connect(func(body): print("ARROW_HIT body=%s pos=%s" % [body.name, bullet.position])))
	Input.action_press("shoot")
	await _frames(24)
	Input.action_release("shoot")
	_check(chapter.state.stage == "opened", "real arrow hits remote sigil and opens collision gate")
	if chapter.state.stage != "opened":
		print("ARROW_DIAG shots=%d facing=%d target=%s active=%s" % [chapter.player.shots_fired, chapter.player.facing, chapter.sigil.position, chapter.sigil.active])
		quit(1)
		return
	await _walk(815)
	await _interact()
	_check(chapter.state.stage == "rescued", "free physical workers at prison")
	await _walk(1230)
	await _interact()
	await _walk(2010)
	await _interact()
	_check(chapter.state.stage == "surveyed", "Aliang and leaking wedge inspected in order")
	await _interact()
	_check(chapter.state.stage == "surveyed", "early extraction cannot bypass two supports")
	for key in ["left", "right"]:
		await _walk(1540)
		await _interact()
		_check(chapter.state.carrying, "real interaction lifts timber")
		await _walk(chapter.anchor(key).x)
		await _interact()
	_check(chapter.state.stage == "braced", "two timber deliveries brace stone gate")
	await _capture("02-braced")
	await _walk(2010)
	await _interact()
	_check(chapter.state.stage == "core_taken", "wedge extraction after bracing")
	await _walk(1020)
	await _interact()
	_check(chapter.state.stage == "forging", "return trip delivers iron core to Gongye Heng")
	# Recreate the scene, preserving disk state, never teleporting to a prop.
	chapter.queue_free()
	await _frames(3)
	chapter = SCENE.instantiate()
	chapter.save_path = "res://story/chapter_v2/.local/playthrough.json"
	root.add_child(chapter)
	chapter._start(true)
	await _frames(8)
	_check(chapter.state.stage == "forging" and chapter.player.is_on_floor(), "close/reopen restores forging at a safe grounded anchor")
	await _walk(1020)
	for index in 3:
		var budget := 180
		while (chapter.forge_phase < 0.40 or chapter.forge_phase > 0.55 or chapter.hammer_cooldown > 0) and budget > 0:
			await _frames(1)
			budget -= 1
		await _interact()
	_check(chapter.state.stage == "axe_forged", "three timed input hits forge the axe")
	await _capture("03-forged")
	await _walk(2530)
	await _interact()
	_check(chapter.state.stage == "completed", "axe test opens black-water rock and finishes this slice")
	await _walk(2830)
	await _interact()
	_check(chapter.local_paused and chapter.save_ok, "chapter exit confirms saved completion")
	_check(_walking_distance > 6000, "over 6000 world units traversed with real movement input")
	print("CHAPTER_PLAYTHROUGH_COUNTS checks=%d failures=%d walked=%.1f" % [checks, failures, _walking_distance])
	await _capture("04-complete")
	chapter.queue_free()
	await _frames(3)
	quit(1 if failures else 0)

func _capture(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		var error := root.get_texture().get_image().save_png("res://story/chapter_v2/.local/" + label + ".png")
		_check(error == OK, "real render captured " + label)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _walk(x: float) -> void:
	var budget := 650
	while absf(chapter.player.position.x - x) > 12 and budget > 0:
		var before: float = chapter.player.position.x
		var right := x > before
		Input.action_release("move_left" if right else "move_right")
		Input.action_press("move_right" if right else "move_left")
		await _frames(1)
		_walking_distance += absf(chapter.player.position.x - before)
		budget -= 1
	Input.action_release("move_left")
	Input.action_release("move_right")
	await _frames(3)
	_check(absf(chapter.player.position.x - x) <= 20 and chapter.player.is_on_floor(), "walk to grounded interaction x=%d" % x)

func _interact() -> void:
	Input.action_press("interact")
	await _frames(2)
	Input.action_release("interact")
	await _frames(2)

func _check(value: bool, label: String) -> void:
	checks += 1
	if value:
		print("PASS: " + label)
	else:
		failures += 1
		printerr("FAIL: " + label)
