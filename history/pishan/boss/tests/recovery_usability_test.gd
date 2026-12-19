extends SceneTree
const SESSION := preload("res://maps/painted_session.tscn")
const SUMMIT_INPUT := preload("integrated_campaign_test.gd").SummitInput
var session: Node2D
var map: Node2D
var player: CharacterBody2D
var failures := 0
var hits: Array = []
var revivals := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	session = SESSION.instantiate()
	session.save_path = "user://usability_"+str(Time.get_ticks_usec())+".json"
	root.add_child(session)
	await _ticks(8)
	_check(session._panel.find_child("JourneyGuide",true,false) != null, "title explains route and actual bow/axe use")
	_button("新旅程").pressed.emit()
	await _ticks(12)
	map = session.map
	player = map.player
	_check(player.is_on_floor() and not player.controls_frozen, "New Journey button starts controllable grounded play")
	_check(map.objective.text.contains("后羿弓") and map.shortcuts.text.contains("双跳") and map.shortcuts.text.contains("Esc") and map.shortcuts.text.contains("Tab"), "fresh HUD identifies goal, jump and pause/menu keys")
	var start: Vector2 = player.global_position
	_key(KEY_D,true)
	await _ticks(42)
	_key(KEY_D,false)
	_check(player.global_position.x > start.x+200, "physical D key moves along actual foothill")
	var ground_y: float = player.global_position.y
	await _tap(KEY_SPACE)
	await _ticks(10)
	await _tap(KEY_SPACE)
	_check(player.jumps_used == 2 and player.global_position.y < ground_y-40, "two physical Space presses perform actual double jump")
	await _ticks(85)
	_check(player.is_on_floor(), "double jump lands safely without control lock")
	await _tap(KEY_ESCAPE)
	var paused_at: Vector2 = player.global_position
	_key(KEY_D,true)
	await _ticks(10)
	_key(KEY_D,false)
	_check(map.controls.settings_open and player.controls_frozen and player.global_position.distance_to(paused_at)<1, "Esc settings pauses actual movement")
	await _tap(KEY_ESCAPE)
	_check(not map.controls.settings_open and not player.controls_frozen, "Esc closes settings and resumes")
	# Restore an earned-bow save fixture; full physical acquisition is already
	# covered by the delivered stage2 continuous campaign test.
	map.apply_campaign({"progress":{"has_bow":true,"has_axe":false,"has_soul":false,"won":false},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{}})
	await _ticks(10)
	_check(map.shortcuts.text.contains("射箭") and map.shortcuts.text.contains(map.controls.prompt("shoot")), "earned bow leaves a persistent current-key shooting hint")
	_key(KEY_A,true)
	for i in 90:
		await _ticks(1)
		if absf(player.global_position.x-map.trial_entry.x)<8:
			break
	_key(KEY_A,false)
	await _ticks(3)
	_check(map.hint.text.contains("试炼"), "walking to left foothill reveals trial interaction prompt")
	var entrance: Vector2 = player.global_position
	await _tap(KEY_E)
	_check(map.trial_active and map.trial.health == 3, "physical E at actual entrance starts trial with three health")
	map.trial.player_damaged.connect(func(health: int): hits.append(health))
	map.trial.player_revived.connect(func(): revivals += 1)
	await _ticks(65)
	await _tap(KEY_TAB)
	var phase: float = map.trial.attack_phase
	var hp: int = map.trial.health
	await _ticks(90)
	_check(session._menu_open and map.trial.paused and map.trial.health == hp and is_equal_approx(phase,map.trial.attack_phase), "Tab journey menu pauses real enemy attacks")
	await _tap(KEY_TAB)
	_check(not session._menu_open and not player.controls_frozen, "Tab resumes trial")
	for i in 1100:
		await _ticks(1)
		if not map.trial_active:
			break
	print("OBSERVED enemy_hit_health=",hits," revivals=",revivals)
	_check(hits.size() == 6 and revivals == 1, "real enemy bolts cause six hits and exactly one lamp revival")
	_check(not map.trial_active and map.trial.failed and player.get_parent() == map, "second depletion returns to overworld without direct damage calls")
	await _ticks(8)
	_check(player.is_on_floor() and not player.controls_frozen and player.global_position.distance_to(entrance)<12, "failure returns alive and controllable at the actual entrance")
	_check(map.message.text.contains("试炼未通过") and map.message.text.contains("重试"), "failure leaves readable retry feedback after trial HUD disappears")
	await _tap(KEY_E)
	_check(map.trial_active and map.trial.health == 3 and not map.trial.revived, "E retries immediately with reset trial health")
	await _tap(KEY_D) # Entered by walking left; face the guardian before firing.
	_key(KEY_J,true)
	await _ticks(170)
	_key(KEY_J,false)
	_check(map.trial.trial_won and player.shots_fired>0 and map.world_state.get("trial_cleared",false), "real J arrows damage guardian and clear retried trial")
	_check(session.SAVE.read_save(session.save_path).data.world_state.get("trial_cleared",false), "trial victory automatically saves")
	await _tap(KEY_E)
	await _ticks(6)
	_check(not map.trial_active and player.is_on_floor(), "E returns from victorious trial to entrance")
	await _tap(KEY_TAB)
	_button("保存并返回标题").pressed.emit()
	await _ticks(6)
	_check(session._title_open and _button("继续旅程") != null and not _button("继续旅程").disabled, "save-and-title exposes enabled Continue button")
	_button("继续旅程").pressed.emit()
	await _ticks(12)
	_check(map.has_bow and map.world_state.get("trial_cleared",false) and not player.controls_frozen and player.is_on_floor(), "Continue restores earned progress on safe playable ground")
	map.apply_campaign({"progress":{"has_bow":true,"has_axe":true,"has_soul":true,"won":false},"checkpoints":{"mountain":"summit","underworld":"underworld_portal"},"active_region":"mountain","world_state":map.world_state.duplicate(true)})
	await _ticks(12)
	_check(map.hint.text.contains("劈山") and map.hint.text.contains(map.controls.prompt("axe_attack")), "summit tells player the real axe interaction key")
	await SUMMIT_INPUT.play(map, _ticks, _check, session._ending)
	_check(map.won and map.central_split.opened and session._ending.visible, "bound axe_attack opens the actual central route and ending")
	session._ending.hide()
	await _ticks(4)
	_check(not player.controls_frozen, "ending returns to controllable exploration")
	print("USABILITY failures=",failures)
	quit(0 if failures==0 else 1)

func _button(text: String) -> Button:
	for node in session._panel.find_children("*","Button",true,false):
		if node.text == text:
			return node
	return null

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)

func _tap(code: Key) -> void:
	_key(code,true)
	await _ticks(2)
	_key(code,false)
	await _ticks(2)

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ",label)
	else:
		failures+=1
		printerr("FAIL: ",label)
