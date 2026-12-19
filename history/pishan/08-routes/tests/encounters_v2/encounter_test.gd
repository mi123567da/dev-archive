extends SceneTree
## Real key events drive the normal player, bow, arrow collision and enemy attacks.
const SCENE := preload("res://combat/encounters_v2/encounter.tscn")
const SAVE := preload("res://maps/painted_save.gd")
var room: Node2D
var failures := 0
var checks := 0
var path := ""
var capture := false
var restore_only := false
var events: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	path = ProjectSettings.globalize_path("res://../evidence/test_progress.json")
	for arg in OS.get_cmdline_user_args():
		if arg == "--capture": capture = true
		if arg == "--restore-only": restore_only = true
	if restore_only:
		await _restore_process()
		return
	# This dedicated filename belongs to this test, never the user's campaign.
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	await _open_room()
	_check(room.state == "ready" and not room.player.can_shoot,"fresh room is safe until E starts")
	await _tap(KEY_E)
	_check(room.state == "fighting" and room.wave == 1 and room.enemies.size() == 2,"mapped E starts melee and ranged wave")
	var melee: Node2D = room.enemies[0]
	var ranged: Node2D = room.enemies[1]
	var patrol_x: float = melee.position.x
	await _frames(15)
	_check(melee.position.x != patrol_x and absf(melee.position.x-melee.home.x) < melee.patrol_radius+2,"melee patrols inside its home boundary")
	_check(ranged.state == "windup" and ranged.attacks_fired == 0,"ranged attack starts with a visible windup, no early shot")
	await _capture("01-warning")
	# A real movement event changes the target, not the locked aim point.
	var aim: Vector2 = ranged.locked_target
	_key(KEY_D,true)
	await _frames(10)
	_key(KEY_D,false)
	_check(ranged.locked_target == aim and absf(room.player.position.x-150)>40,"ranged aim is locked during real player movement")
	# Pause through the actual Esc controls menu while a warning is active.
	await _tap(KEY_ESCAPE)
	var player_at: Vector2 = room.player.position
	var enemy_at: Vector2 = melee.position
	var timer: float = ranged.state_time
	var elapsed: float = room.elapsed
	_key(KEY_J,true)
	_key(KEY_D,true)
	await _frames(40)
	_key(KEY_J,false)
	_key(KEY_D,false)
	_check(room.paused and room.controls.settings_open,"Esc settings menu pauses encounter")
	_check(room.player.position == player_at and melee.position == enemy_at and ranged.state_time == timer and room.elapsed == elapsed,"pause freezes player, patrol and warning clocks")
	_check(room.player.shots_fired == 0 and room.projectiles.is_empty(),"pause blocks real shooting input and enemy launches")
	await _capture("02-paused")
	await _tap(KEY_ESCAPE)
	await _frames(8)
	_check(not room.paused and not room.controls.settings_open,"Esc resumes combat")
	# The first win is achieved from this normal start by holding mapped J.
	_key(KEY_J,true)
	var shot_before: int = room.player.shots_fired
	for frame in 800:
		await _frames(1)
		if room.state != "fighting": break
	_key(KEY_J,false)
	await _frames(3)
	_check(room.player.shots_fired > shot_before and room.state == "won","real J arrows can defeat both waves without hit()/health injection")
	_check(room.wave == 2 and room.warning_history.has("bolt") and room.warning_history.has("slam"),"guardian shows two distinct attack patterns")
	_check(room.health > 0 and room.world_state.get(room.FIRST_WIN_KEY,false),"living victory sets dedicated first-win state")
	_check(room.projectiles.is_empty() and _arrows() == 0 and room.enemies.all(func(e):return not e.attack_enabled),"victory ceases all enemy attacks and clears arrows and bolts")
	_check(room.save_success and SAVE.read_save(path).ok and SAVE.read_save(path).data.world_state.get(room.FIRST_WIN_KEY,false),"first victory is actually saved via existing campaign save contract")
	_check(not room.world_state.has("trial_cleared") and not room.world_state.has("shortcut_open") and not SAVE.read_save(path).data.progress.won,"optional battle never claims main trial or final-story victory")
	var won_hp: int = room.health
	await _frames(120)
	_check(room.health == won_hp and room.projectiles.is_empty(),"won room remains safe after two seconds")
	await _capture("03-victory")
	# Re-enter a new instance from disk, not the in-memory world dictionary.
	await _close_room()
	await _open_room()
	_check(room.state == "cleared" and room.enemies.is_empty() and room.world_state.get(room.FIRST_WIN_KEY,false),"fresh scene restores first win and stays peaceful")
	await _tap(KEY_E)
	_check(room.state == "fighting" and room.health == 4 and room.wave == 1,"E starts a replay with full health")
	# Lose by standing still; no direct damage or health setter is used.
	for frame in 1500:
		await _frames(1)
		if room.state != "fighting": break
	_check(room.state == "failed" and room.health == 0,"standing still naturally fails from enemy bolts")
	_check(room.projectiles.is_empty() and room.enemies.all(func(e):return not e.attack_enabled),"failure cancels pending warnings and clears live enemy fire")
	var stopped_x: float = room.player.position.x
	_key(KEY_D,true)
	_key(KEY_J,true)
	await _frames(50)
	_key(KEY_D,false)
	_key(KEY_J,false)
	_check(room.player.position.x == stopped_x and _arrows() == 0 and room.health == 0,"failed room freezes movement and shooting")
	_check(SAVE.read_save(path).data.world_state.get(room.FIRST_WIN_KEY,false),"failure preserves an earlier saved first win")
	await _capture("04-failure")
	await _tap(KEY_E)
	_check(room.state == "fighting" and room.health == 4 and room.wave == 1 and room.enemies.size()==2,"E retries after death with a clean wave and reset health")
	# Approach melee with actual D, then walk back beyond its pursuit boundary.
	_key(KEY_D,true)
	await _frames(32)
	_key(KEY_D,false)
	_check(room.enemies[0].state in ["chase","windup","recover"],"melee detects a player entering its leash")
	for frame in 120:
		await _frames(1)
		if room.enemies[0].state == "windup":break
	_check(room.enemies[0].state == "windup" and room.enemies[0].attack_kind == "slash","melee prewarns a locked slash before damage")
	await _capture("06-melee-warning")
	var slash: Node2D = room.enemies[0]
	var hp_before: int = room.health
	_key(KEY_SPACE,true)
	await _frames(1)
	_key(KEY_SPACE,false)
	await _frames(28)
	_check(room.player.position.y < room.FLOOR_Y-90 and room.health == hp_before,"real jump clears the slash danger height during warning")
	_key(KEY_A,true)
	await _frames(40)
	_key(KEY_A,false)
	_check(room.player.position.x < slash.home.x-slash.leash_radius and slash.state != "windup","walking beyond leash cancels the melee warning")
	var attack_count: int = slash.attacks_fired
	await _frames(70)
	_check(slash.attacks_fired == attack_count and absf(slash.position.x-slash.home.x) <= slash.patrol_radius+2,"melee returns to patrol and stops attacking beyond leash")
	# Live projectile pause (also freezes a player arrow and actor animation).
	_key(KEY_J,true)
	for frame in 120:
		await _frames(1)
		if not room.projectiles.is_empty() and _arrows()>0: break
	_key(KEY_J,false)
	if room.projectiles.is_empty():
		_check(false,"live projectile exists for pause test")
	else:
		await _tap(KEY_ESCAPE)
		var bolt: Node2D = room.projectiles[0].node
		var bolt_at: Vector2 = bolt.position
		var arrow: Node2D = _first_arrow()
		var arrow_at: Vector2 = arrow.position if is_instance_valid(arrow) else Vector2.ZERO
		var live_hp: int = room.health
		await _frames(70)
		_check(bolt.position == bolt_at and room.health == live_hp,"pause freezes live bolt and damage")
		_check(is_instance_valid(arrow) and arrow.position == arrow_at,"pause freezes an already fired player arrow")
		await _tap(KEY_ESCAPE)
		await _frames(3)
		_check(bolt.position != bolt_at,"live projectile resumes after menu closes")
	await _close_room()
	await _boundaries()
	print("ENCOUNTERS_V2 checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)

func _boundaries() -> void:
	# Small controlled tests supplement, and do not replace, the real-input runs above.
	await _open_room()
	await _tap(KEY_E)
	# Trigger guardian wave via normal arrows, then stop to test its slam dodge.
	_key(KEY_J,true)
	for frame in 400:
		await _frames(1)
		if room.wave == 2:break
	_key(KEY_J,false)
	_check(room.wave == 2,"second input run reaches the guardian")
	for frame in 350:
		await _frames(1)
		if room.enemies[0].attack_kind == "slam" and room.enemies[0].state == "windup":break
	var guard: Node2D = room.enemies[0]
	_check(guard.attack_kind == "slam" and guard.state == "windup","guardian gives 1.15 seconds of locked ground warning")
	await _capture("07-guardian-warning")
	var locked: Vector2 = guard.locked_target
	var hp: int = room.health
	_key(KEY_D,true)
	_key(KEY_SPACE,true)
	await _frames(1)
	_key(KEY_SPACE,false)
	await _frames(38)
	_key(KEY_D,false)
	await _frames(35)
	print("SLAM_DODGE locked=%s player=%s hp=%d->%d state=%s" % [locked,room.player.position,hp,room.health,guard.state])
	_check(guard.locked_target == locked and room.player.position.x > locked.x+125 and room.health == hp,"real jump plus movement avoids the incoming bolt and locked slam")
	# Hurt/death contract and pending warning cancellation in a controlled enemy fixture.
	guard.hit()
	_check(guard.health == guard.max_health-1,"existing zero-argument hit contract reduces guardian health")
	for index in guard.max_health:
		guard.hit()
	await _frames(2)
	_check(guard.health == 0 and guard.state == "dead" and not guard.attack_enabled,"death is idempotent and cancels attacks")
	# Saving failure must be visible and recoverable, without discarding world flags.
	room.world_state["unrelated_flag"] = true
	room.save_path = path.get_base_dir().path_join("missing-parent/progress.json")
	room.retry_save()
	_check(not room.save_success and room.save_message.contains("尚未"),"write failure is reported instead of claiming persistence")
	room.save_path = path
	room.retry_save()
	_check(room.save_success and SAVE.read_save(path).data.world_state.get("unrelated_flag",false),"save retry succeeds and retains unrelated world state")
	await _close_room()

func _restore_process() -> void:
	await _open_room()
	_check(room.state == "cleared" and room.world_state.get(room.FIRST_WIN_KEY,false),"separate process restores first victory from disk")
	var before: Vector2 = room.player.position
	await _frames(80)
	_check(room.enemies.is_empty() and room.projectiles.is_empty() and room.player.position == before,"restored victory does not force another battle")
	await _capture("05-restored")
	await _close_room()
	print("ENCOUNTERS_V2_RESTORE checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)

func _open_room() -> void:
	room = SCENE.instantiate()
	room.save_path = path
	root.add_child(room)
	await _frames(4)
	room.controls._restore_defaults()
	await _frames(2)

func _close_room() -> void:
	for key in [KEY_A,KEY_D,KEY_J,KEY_SPACE,KEY_E,KEY_ESCAPE]:
		_key(key,false)
	room.queue_free()
	await _frames(3)

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)

func _tap(code: Key) -> void:
	_key(code,true)
	await _frames(1)
	_key(code,false)
	await _frames(2)

func _arrows() -> int:
	return get_nodes_in_group("bullet").size()

func _first_arrow() -> Node2D:
	return get_first_node_in_group("bullet")

func _capture(label: String) -> void:
	if not capture:return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var file := path.get_base_dir().path_join(label+".png")
	_check(image.save_png(file) == OK,"GUI capture saved: "+label)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame

func _check(ok: bool, description: String) -> void:
	checks += 1
	if ok: print("PASS: "+description)
	else:
		failures += 1
		printerr("FAIL: "+description)
