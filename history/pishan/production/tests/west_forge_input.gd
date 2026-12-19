extends RefCounted

## Drive the embedded chapter after interacting with the main-map forge landmark.
## Read chapter state for assertions and timing, and make progress only through Input.
static func play(map: Node2D, settle: Callable, interact: Callable, check: Callable) -> bool:
	await settle.call(6)
	var bridge = map.chapter_bridge
	var entered: bool = bridge.active and map.session_paused and not map.has_axe
	check.call(entered, "forge landmark opens the chapter and does not award the axe")
	if not entered:
		return false
	var chapter = bridge.chapter
	if not await _walk(chapter, 430, settle, check):
		return false
	var shots: int = chapter.player.shots_fired
	Input.action_press("shoot")
	await settle.call(24)
	var held: bool = chapter.state.stage == "sealed" and chapter.player.shots_fired == shots
	Input.action_release("shoot")
	check.call(held, "charging alone neither fires nor opens the forge gate")
	# Release is consumed on the next physics step, then the arrow must reach the sigil.
	for tick in 60:
		await settle.call(1)
		if chapter.state.stage == "opened":
			break
	check.call(chapter.player.shots_fired == shots + 1, "one release fires exactly one arrow")
	if not _stage(chapter, "opened", "real arrows open the chapter gate", check):
		return false
	for step in [["workers", "rescued", "interaction frees the workers"],
			["aliang", "guided", "interaction with Aliang advances the chapter"],
			["wedge", "surveyed", "interaction inspects the iron wedge"]]:
		if not await _use(chapter, step[0], settle, interact, check):
			return false
		if not _stage(chapter, step[1], step[2], check):
			return false
	for side in ["left", "right"]:
		if not await _use(chapter, "wood", settle, interact, check):
			return false
		if not await _use(chapter, side, settle, interact, check):
			return false
	if not _stage(chapter, "braced", "both beams are carried and installed", check):
		return false
	if not await _use(chapter, "wedge", settle, interact, check):
		return false
	if not _stage(chapter, "core_taken", "interaction takes the supported iron wedge", check):
		return false
	if not await _use(chapter, "forge", settle, interact, check):
		return false
	if not _stage(chapter, "forging", "interaction at the forge delivers the core and starts forging", check):
		return false
	for hit in 3:
		var budget := 180
		while (chapter.forge_phase < 0.40 or chapter.forge_phase > 0.55 or chapter.hammer_cooldown > 0) and budget > 0:
			await settle.call(1)
			budget -= 1
		if budget == 0:
			check.call(false, "forge meter reaches hammer window %d" % (hit + 1))
			return false
		await interact.call()
	if not _stage(chapter, "axe_forged", "three timed hits forge the axe", check):
		return false
	check.call(not map.has_axe, "the main map axe reward is still locked before the rock trial")
	if not await _use(chapter, "rock", settle, interact, check):
		return false
	if not _stage(chapter, "completed", "axe is tested on rock before reward", check):
		return false
	if not await _use(chapter, "exit", settle, interact, check):
		return false
	await settle.call(6)
	var returned: bool = (not bridge.active and map.has_axe and map.player.can_axe
		and not map.session_paused and not map.player.controls_frozen and map.player.is_on_floor()
		and map.player.global_position.distance_to(map.landmark_position("forge")) < 12)
	check.call(returned, "chapter exit returns to playable ground at the west forge with the axe")
	return returned

static func _stage(chapter: Node2D, expected: String, message: String, check: Callable) -> bool:
	var actual: String = chapter.state.stage
	check.call(actual == expected, "%s (stage=%s)" % [message, actual])
	return actual == expected

static func _use(chapter: Node2D, target: String, settle: Callable, interact: Callable, check: Callable) -> bool:
	if not await _walk(chapter, chapter.anchor(target).x, settle, check):
		return false
	await interact.call()
	return true

static func _walk(chapter: Node2D, x: float, settle: Callable, check: Callable) -> bool:
	var budget := 650
	while absf(chapter.player.position.x - x) > 12 and budget > 0:
		var right: bool = x > chapter.player.position.x
		Input.action_release("move_left" if right else "move_right")
		Input.action_press("move_right" if right else "move_left")
		await settle.call(1)
		budget -= 1
	Input.action_release("move_left")
	Input.action_release("move_right")
	await settle.call(3)
	var reached: bool = absf(chapter.player.position.x - x) <= 20 and chapter.player.is_on_floor()
	check.call(reached, "chapter reaches grounded interaction x=%d" % x)
	return reached
