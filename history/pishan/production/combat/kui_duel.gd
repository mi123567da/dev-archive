extends Node2D
## A self-contained encounter. The campaign keeps its own player, clock and save.
signal left
const HERO := preload("res://character/visual_v2/hero_actor_v2.gd")
const SCORE := preload("res://audio_v2/kui_score.gd")
const DISPLAY := preload("res://combat/kui_display.gd")
const SIZE := Vector2(1280, 720)
const FLOOR_Y := 552.0
const TOTAL := 18
const HEARTS := 5
const STRIKE_RADIUS := 86.0
const WAVE_HIT_HEIGHT := 54.0
const PAUSE_BOX := Rect2(1150, 20, 110, 52)
const ACCEPT_BOX := Rect2(396, 467, 238, 60)
const BACK_BOX := Rect2(648, 467, 238, 60)
const HOME := Vector2(270, FLOOR_Y)
var controls: Node
var mode := "ready"
var beat := ""
var phase := 1
var health := HEARTS
var strength := TOTAL
var clock := 0.0
var elapsed := 0.0
var timer := 0.0
var duration := 0.0
var rounds := 0
var x_marks := PackedFloat32Array()
var wave_x := 0.0
var wave_done := false
var hero_pos := HOME
var velocity_y := 0.0
var core := Vector2(982, 392)
var sparks: Array[Dictionary] = []
var bolts: Array[Dictionary] = []
var flash := 0.0
var stagger := 0.0
var shield := 0.0
var swing := 0.0
var bow_wait := 0.0
var invincible := 0.0
var defeat := 0.0
var chain := 0
var parries := 0
var feedback := ""
var feedback_time := 0.0
var defeated_by := ""
var best := false
var choice := 0
var record := 0.0
var _record_file: String
var _wait_for_shot_release := false
var _queued_jump := 0.0
var _queued_swing := false
var archery:=preload("res://bow/archery.gd").new()
var _release_charge := 0.0
var _air_x:=0.0
var _heading:=1
var _rage := false
var _base := Node2D.new()
var hero := HERO.new()
var score := SCORE.new()
var art := DISPLAY.new()
var _front := Node2D.new()

func setup(bindings: Node, menu_theme: Theme, record_file: String) -> void:
	controls = bindings
	_record_file = record_file
	art.setup(menu_theme)
	_load_record()

func _ready() -> void:
	name = "ThunderCourt"
	add_child(archery)
	archery.origin=Vector2(0,-99)
	archery.radius=58
	add_child(_base)
	_base.position = HOME
	_base.scale = Vector2(-0.308, 0.308)
	_base.add_child(hero)
	add_child(_front)
	_front.draw.connect(_draw_front)
	add_child(score)
	get_viewport().size_changed.connect(_fit)
	_fit()
	_update_prompt()
	controls.device_changed.connect(_update_prompt)
	score.cue("intro")

func _fit() -> void:
	var area := get_viewport_rect().size
	scale = Vector2.ONE * minf(area.x / SIZE.x, area.y / SIZE.y)
	position = (area - SIZE * scale) * 0.5

func _load_record() -> void:
	var saved := ConfigFile.new()
	if FileAccess.file_exists(_record_file) and saved.load(_record_file) == OK:
		var fastest: Variant = saved.get_value("duel", "seconds", 0.0)
		if (fastest is float or fastest is int) and is_finite(float(fastest)) and fastest > 0:
			record = float(fastest)

func _save_record() -> void:
	if record > 0.0 and record <= elapsed:
		return
	var saved := ConfigFile.new()
	saved.set_value("duel", "seconds", elapsed)
	best = saved.save(_record_file) == OK
	if best:
		record = elapsed

func _update_prompt(_device := "") -> void:
	art.bind(controls)
	_front.queue_redraw()

func _start() -> void:
	mode = "fight"
	phase = 1
	health = HEARTS
	strength = TOTAL
	elapsed = 0.0
	rounds = 0
	parries = 0
	chain = 0
	_rage = false
	best = false
	hero_pos = HOME
	velocity_y = 0.0
	flash = 0.0
	stagger = 0.0
	shield = 0.0
	bow_wait = 0.0
	swing = 0.0
	invincible = 0.0
	defeat = 0.0
	feedback_time = 0.0
	bolts.clear()
	sparks.clear()
	x_marks.clear()
	hero.reset_motion()
	_base.position = HOME
	_base.scale = Vector2(-0.308, 0.308)
	_base.modulate = Color.WHITE
	_clear_input()
	score.set_paused(false)
	score.cue("intro")
	_set_beat("tell_wave", 1.65)

func _clear_input() -> void:
	_wait_for_shot_release = Input.is_action_pressed("shoot")
	_queued_jump = 0.0
	_queued_swing = false
	_cancel_bow()

func _cancel_bow() -> void:
	archery.cancel()
	bow_wait = 0.0
	_release_charge = 0.0
	hero.set_bow_pose(archery.aim, 0.0, false, false)

func _exit_tree() -> void:
	_cancel_bow()

func _sync_bow_pose(speed: float) -> void:
	# Cooldown can end before release_time. A fresh draw takes precedence.
	var releasing: bool = not archery.drawing and archery.release_time > 0.0
	var active: bool = archery.drawing or releasing
	var facing := -1.0 if speed < -1.0 and swing < 0.26 and bow_wait < 0.16 else 1.0
	if active:
		# Flip only the left-facing art. Aim and the jump heading stay in world space.
		facing = -signf(_base.scale.x) if is_zero_approx(archery.aim.x) else signf(archery.aim.x)
	_base.scale = Vector2(-facing, 1.0) * 0.308
	hero.set_bow_pose(archery.aim, _release_charge if releasing else archery.charge, active, releasing)

func _set_beat(next: String, seconds: float) -> void:
	beat = next
	timer = seconds
	duration = seconds
	match next:
		"tell_wave":
			wave_done = false
			wave_x = 880
			score.cue("charge")
		"wave":
			flash = 0.42
			score.cue("wave")
		"tell_bolt":
			x_marks.clear()
			x_marks.append(hero_pos.x)
			if phase == 2:
				x_marks.append(hero_pos.x + (268.0 if hero_pos.x < 413 else -268.0))
			score.cue("charge")
		"bolt":
			flash = 0.9
			score.cue("thunder")
			for mark in x_marks:
				if absf(mark - hero_pos.x) < STRIKE_RADIUS:
					_hurt("雷印落在脚下。看见红圈就横移，跳起也会被击中。")
					break
		"rage":
			phase = 2
			flash = 0.66
			score.cue("rage")

func _advance() -> void:
	match beat:
		"tell_wave": _set_beat("wave", 1.36 if phase == 1 else 1.13)
		"tell_bolt": _set_beat("bolt", 0.42)
		"rage": _set_beat("tell_bolt", 1.25)
		"wave", "bolt": _set_beat("open", 1.55 if phase == 1 else 1.28)
		"open":
			rounds += 1
			if _rage:
				_rage = false
				_set_beat("rage", 1.4)
			elif rounds % 2:
				_set_beat("tell_bolt", 1.38 if phase == 1 else 1.02)
			else:
				_set_beat("tell_wave", 1.22 if phase == 1 else 0.87)

func handle(event: InputEvent) -> void:
	if mode=="fight":archery.observe(event)
	if event.is_action_released("shoot"):
		_wait_for_shot_release = false
	var pointer := event is InputEventMouseButton or event is InputEventScreenTouch
	if event is InputEventMouseMotion and mode != "fight":
		var over := to_local(event.position)
		if ACCEPT_BOX.has_point(over) or BACK_BOX.has_point(over):
			choice = int(BACK_BOX.has_point(over))
			_front.queue_redraw()
		return
	if not event.is_pressed() or event.is_echo() or mode == "finish" or mode == "left":
		return
	var cancel: bool = event is InputEventKey and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)
	var start: bool = event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START
	var at := to_local(event.position) if pointer else Vector2.INF
	var click: bool = event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)
	if mode == "fight":
		if cancel or start or (click and PAUSE_BOX.has_point(at)):
			pause_fight()
		else:
			if event.is_action_pressed("jump"): _queued_jump = 0.14
			if event.is_action_pressed("sword") or event.is_action_pressed(controls.SWORD_POINTER_ACTION): _queued_swing = true
		return
	if cancel or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B) or (click and BACK_BOX.has_point(at)):
		_leave()
		return
	if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") or (event is InputEventKey and event.keycode == KEY_TAB):
		choice = 1 - choice
		_front.queue_redraw()
		return
	if click and ACCEPT_BOX.has_point(at):
		choice = 0
	elif not (event.is_action_pressed("ui_accept") or start or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A)):
		return
	if choice == 1:
		_leave()
	elif mode == "paused":
		_clear_input()
		mode = "fight"
		score.set_paused(false)
	else:
		_start()

func pause_fight() -> void:
	if mode == "fight":
		mode = "paused"
		_clear_input()
		choice = 0
		score.set_paused(true)
		_front.queue_redraw()

func _leave() -> void:
	mode = "left"
	_clear_input()
	score.set_paused(true)
	left.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		pause_fight()
	elif is_node_ready() and (what == NOTIFICATION_DISABLED or what == NOTIFICATION_PAUSED):
		_cancel_bow()

func _physics_process(delta: float) -> void:
	if mode == "paused" or mode == "left": return
	clock += delta
	if mode == "finish":
		defeat = minf(1.0, defeat + delta * 0.78)
		if defeat >= 1.0:
			mode = "won"
			choice = 0
	elif mode == "fight":
		_fight(delta)
	elif mode == "ready":
		hero.update_motion(true, 0, 0, false, delta)
		_sync_bow_pose(0.0)
	core.y = 392.0 + sin(clock * 2.35) * 3.0 - (10.0 * charge() if mode == "fight" else 0.0)
	flash = maxf(0.0, flash - delta * 3.6)
	stagger = maxf(0.0, stagger - delta * 5.2)
	shield = maxf(0.0, shield - delta * 4.5)
	feedback_time = maxf(0.0, feedback_time - delta)
	for i in range(sparks.size() - 1, -1, -1):
		sparks[i].time += delta
		if sparks[i].time > 0.54: sparks.remove_at(i)
	queue_redraw()
	_front.queue_redraw()

func charge() -> float:
	return 1.0 - timer / duration if beat in ["tell_wave", "tell_bolt"] else 0.0

func wave_in_reach() -> bool:
	return wave_x >= hero_pos.x - 24.0 and wave_x <= hero_pos.x + 108.0 and hero_pos.y > FLOOR_Y - 78.0

func _fight(delta: float) -> void:
	# A held accept/fire binding must not launch arrows, stall movement or stop telegraphs.
	# Jump and sword are press events. _clear_input() already cleared their queues.
	if not Input.is_action_pressed("shoot"):
		_wait_for_shot_release = false
	elapsed += delta
	invincible = maxf(0.0, invincible - delta)
	swing = maxf(0.0, swing - delta)
	bow_wait = maxf(0.0, bow_wait - delta)
	var axis := Input.get_axis("move_left", "move_right")
	var previous_x := hero_pos.x
	if absf(axis)>.04:_heading=1 if axis>0 else -1
	if _queued_jump>0 and hero_pos.y==FLOOR_Y:_air_x=280.0*_heading
	if absf(axis)>.04:_air_x=axis*398.0
	elif Input.is_action_pressed("move_down"):_air_x=0
	var run_speed:=axis*398.0 if hero_pos.y==FLOOR_Y and _queued_jump<=0 else _air_x
	hero_pos.x=clampf(hero_pos.x+run_speed*delta,82.0,742.0)
	if _queued_jump > 0 and hero_pos.y == FLOOR_Y:
		velocity_y = -708.0
		_queued_jump = 0.0
		score.cue("jump")
	_queued_jump = maxf(0.0, _queued_jump - delta)
	velocity_y += 1730.0 * delta
	hero_pos.y = minf(hero_pos.y + velocity_y * delta, FLOOR_Y)
	if hero_pos.y == FLOOR_Y: velocity_y = 0.0
	var speed := (hero_pos.x - previous_x) / delta
	_base.position = hero_pos
	_base.modulate = Color(1.0, 0.60, 0.57) if invincible > 0.72 else Color.WHITE
	hero.update_motion(hero_pos.y == FLOOR_Y, speed, velocity_y, false, delta)
	archery.position=hero_pos
	var hurt: bool = hero.sprite != null and hero.sprite.animation == &"hurt"
	var active: bool = not _wait_for_shot_release and not _queued_swing and swing < 0.32 and not hurt
	var shot:=archery.update_draw(delta,active,_heading,core-hero_pos-archery.origin)
	if _queued_swing and swing <= 0.0:
		swing = 0.52
		hero.play_action(&"sword")
		score.cue("slash")
	elif not shot.is_empty():
		bow_wait=0.22
		_release_charge = shot.q # update_draw resets charge on the firing tick.
		score.cue("shot")
		shot.from=hero_pos+shot.start
		shot.pos=shot.from
		shot.open=beat=="open"
		shot.power=3 if shot.q>=.98 else (2 if shot.q>.46 else 1)
		bolts.append(shot)
	_queued_swing=false
	_sync_bow_pose(speed)
	for i in range(bolts.size() - 1, -1, -1):
		var bolt := bolts[i]
		bolt.time += delta
		if bolt.has("velocity"):
			var previous:Vector2=bolt.pos
			bolt.pos+=archery.projected(bolt.velocity,bolt.gravity,delta)
			bolt.velocity.y+=bolt.gravity*delta
			if archery.along(previous,bolt.pos,core,58.0):
				bolts.remove_at(i)
				if bolt.open or beat=="open":
					_hit(int(bolt.power))
					if mode!="fight":return
				else:shield=1.0
			elif bolt.time>2.0 or bolt.pos.y>FLOOR_Y+30.0 or bolt.pos.x<0.0 or bolt.pos.x>1290.0:
				bolts.remove_at(i)
			continue
		if bolt.time >= 0.235:
			bolts.remove_at(i)
			if bolt.open or beat == "open":
				_hit(int(bolt.power))
				if mode != "fight": return
			else:
				shield = 1.0
	if beat == "wave":
		wave_x = lerpf(880.0, -66.0, 1.0 - timer / duration)
		if not wave_done and wave_in_reach() and swing >= 0.27:
			wave_done = true
			parries += 1
			score.cue("perfect")
			_feedback("借雷反击", 0.78)
			var origin := Vector2(wave_x, FLOOR_Y - 34.0)
			sparks.append({"pos": origin, "time": 0.0, "gold": true})
			bolts.append({"from": origin, "time": 0.0, "open": true, "power": 4})
		elif not wave_done and absf(wave_x - hero_pos.x) < 29.0 and hero_pos.y > FLOOR_Y - WAVE_HIT_HEIGHT:
			wave_done = true
			_hurt("雷浪贴地而来。等它靠近再跳，或迎着雷浪挥剑。")
			if mode != "fight": return
	timer -= delta
	if timer <= 0.0: _advance()

func _feedback(text: String, seconds: float) -> void:
	feedback = text
	feedback_time = seconds

func _hit(power: int) -> void:
	strength = maxi(0, strength - power)
	stagger = 1.0
	chain += 1
	sparks.append({"pos": core, "time": 0.0, "gold": true})
	if strength == 0:
		mode = "finish"
		_clear_input()
		beat = ""
		flash = 0.75
		bolts.clear()
		_save_record()
		score.cue("win")
	else:
		score.cue("hit")
		if strength <= TOTAL / 2 and phase == 1: _rage = true

func _hurt(reason: String) -> void:
	if invincible > 0.0: return
	_cancel_bow()
	health -= 1
	invincible = 0.95
	chain = 0
	hero.play_action(&"hurt")
	score.cue("damage")
	sparks.append({"pos": hero_pos + Vector2.UP * 65.0, "time": 0.0, "gold": false})
	_feedback("气血 −1", 0.58)
	if health <= 0:
		mode = "lost"
		choice = 0
		defeated_by = reason
		bolts.clear()
		score.cue("lost")

func _draw() -> void:
	art.stage(self)

func _draw_front() -> void:
	art.foreground(_front, self)
