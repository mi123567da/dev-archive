extends SceneTree

const SESSION := preload("res://maps/painted_session.gd")
const PASS_BRIDGE := preload("res://combat/encounters_v2/host_bridge.gd")
var failures := 0
var sounds: Array[String] = []
var swings: Array[int] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var session := SESSION.new()
	session.save_path = "res://tests/stealth_fixture/campaign.json"
	root.add_child(session)
	session._title_open = false
	session._panel.hide()
	session._set_paused(false)
	var controls: Node = session.map.controls
	controls._keyboard_events.clear()
	controls._register_defaults()
	controls._apply_bindings()
	session.get_node("AudioBridge").audio.sound_started.connect(func(id: String): sounds.append(id))
	await _ticks(20)
	_key(KEY_SHIFT, true)
	Input.action_press("move_right")
	await _ticks(54)
	Input.action_release("move_right")
	await _ticks(2)
	_check(sounds.has("crawl") and not sounds.has("footstep"), "低姿移动只播放轻响")
	var count := sounds.count("crawl")
	await _ticks(30)
	_check(sounds.count("crawl") == count and session.map.player.hero_rig.sprite.animation == &"crawl", "停步保持低姿且安静")
	_key(KEY_SHIFT, false)
	Input.action_press("move_right")
	await _ticks(22)
	Input.action_release("move_right")
	await _ticks(2)
	_check(sounds.has("footstep"), "起身后恢复普通脚步")

	session.map.has_bow = true
	var room: Node2D = PASS_BRIDGE.open(session)
	if not is_instance_valid(room):
		_check(false, "山隘入口")
		quit(1)
		return
	var player: CharacterBody2D = room.player
	player.sword_swung.connect(func(hits: int): swings.append(hits))
	sounds.clear()
	_key(KEY_SHIFT, true)
	room.retry()
	await _ticks(4)
	_check(Input.is_action_pressed(&"crouch") and player.is_on_floor() and player.is_stealth_active(), "重开后实际落地并识别低姿按键")
	_check(room.warning_history.is_empty() and not sounds.has("crawl"), "首次触地前没有预警，原地无轻响")
	Input.action_press("move_right")
	await _ticks(28)
	Input.action_release("move_right")
	await _ticks(2)
	var melee: Node2D = room.enemies[0]
	var ranged: Node2D = room.enemies[1]
	_check(melee.target_player == player and player != session.map.player and sounds.has("crawl"), "山隘使用独立玩家并接入音频")
	var melee_gap: float = absf(melee.position.x - player.position.x)
	var ranged_gap: float = absf(ranged.position.x - player.position.x)
	_check(melee_gap > 172.0 and melee_gap <= melee.detection_range and ranged_gap > 340.0 and ranged_gap <= ranged.detection_range,
		"实测间距应在站立和低姿警戒距离之间，近战 %.1f，射手 %.1f" % [melee_gap, ranged_gap])
	_check(player.position.x > melee.home.x - melee.leash_radius and melee.state == "patrol" and ranged.state == "patrol", "低姿进入追击边界仍未暴露")
	_key(KEY_K, true)
	_click()
	_key(KEY_SHIFT, false)
	await _ticks(3)
	_check(swings.is_empty() and melee.state == "chase" and ranged.state == "windup", "同帧松开低姿不补剑，站立触发接敌")
	var aim: Vector2 = ranged.locked_target
	_key(KEY_SHIFT, true)
	_key(KEY_K, false)
	await _ticks(3)
	_check(melee.state == "chase" and ranged.locked_target == aim, "低姿不重置已开始的追击和瞄准")
	await _ticks(52)
	_check(ranged.attacks_fired == 1 and not room.projectiles.is_empty(), "远程预警按原时机结算")

	room._finish("abandoned")
	room.retry()
	await _ticks(4)
	_check(player.is_stealth_active() and room.warning_history.is_empty(), "持续按住低姿再战，射手没有抢先锁定")
	Input.action_press("move_right")
	for tick in 120:
		await physics_frame
		if room.enemies[0].position.x - player.position.x <= 60.0:
			break
	Input.action_release("move_right")
	await _ticks(3)
	var close_gap: float = room.enemies[0].position.x - player.position.x
	_check(player.is_stealth_active() and close_gap > 0.0 and close_gap <= 60.0 and room.enemies[0].state == "windup", "低姿近身仍被发现")
	player._swing_sword()
	_check(swings.is_empty(), "低姿挡住直接挥剑")
	_key(KEY_SHIFT, false)
	_key(KEY_K, true)
	await _ticks(2)
	_key(KEY_K, false)
	_click()
	await _ticks(2)
	_check(swings == [1] and player._sword_buffered, "新按 K 命中，左键进入连招缓冲")
	_key(KEY_SHIFT, true)
	await _ticks(2)
	_check(not player._sword_buffered and not player._body_active and player._sword_cooldown > 0.0, "低姿清理缓冲和剑姿，保留冷却")
	_key(KEY_SHIFT, false)
	await _ticks(30)
	_check(swings == [1], "过冷却也不补剑")
	_click()
	await _ticks(2)
	_check(swings == [1, 1], "新按左键有效")

	var remap := InputEventKey.new()
	remap.physical_keycode = KEY_H
	room.controls._keyboard_events["sword"] = [remap]
	room.controls._apply_bindings()
	_key(KEY_SHIFT, true)
	_key(KEY_H, true)
	await _ticks(3)
	_key(KEY_SHIFT, false)
	await _ticks(30)
	_check(swings.size() == 2, "改键按住到起身也不补剑")
	_key(KEY_H, false)
	_key(KEY_SHIFT, true)
	Input.action_press("jump")
	await _ticks(3)
	Input.action_release("jump")
	_key(KEY_H, true)
	await _ticks(2)
	_key(KEY_H, false)
	_check(not player.is_stealth_active() and not player.is_on_floor() and swings.size() == 3, "空中可以新按改键挥剑")
	await _ticks(55)
	_check(player.is_stealth_active(), "按住低姿落地恢复潜行")
	Input.action_press("sprint")
	await _ticks(2)
	_key(KEY_H, true)
	await _ticks(2)
	_check(not player.is_stealth_active() and swings.size() == 4, "短冲优先于潜行且可以挥剑")
	_key(KEY_H, false)
	Input.action_release("sprint")
	_key(KEY_SHIFT, false)
	room.request_exit()
	await _ticks(2)
	session.queue_free()
	await process_frame
	print("STEALTH_GAMEPLAY failures=", failures)
	quit(1 if failures else 0)

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func _click() -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = Vector2(900, 450)
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		Input.parse_input_event(event)

func _ticks(count: int) -> void:
	for index in count:
		await physics_frame

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)
