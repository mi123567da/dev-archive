extends Node2D
## The cave network is a second route between campaign landmarks. All state
## belongs to the host's existing world_state so each journey stays independent.
signal returned(anchor: String)
signal changed
const GRAPH := preload("res://maps/lotus/veins.gd")
const PLANS := preload("res://maps/lotus/chambers.gd")
const MOTOR := preload("res://maps/lotus/lotus_motor.gd")
const HERO := preload("res://character/visual_v2/hero_actor_v2.gd")
const TERRACES := preload("res://maps/lotus/terraces.gd")
const PAINTER := preload("res://maps/lotus/cave_view.gd")
const CHART := preload("res://maps/lotus/travel_chart.gd")
const SOUND := preload("res://maps/lotus/jade_sounds.gd")
const SIZE := Vector2(1280,720)
const MAP_RECT := Rect2(998, 18, 147, 48)
const BACK_RECT := Rect2(1155, 18, 105, 48)
const PLAY_RECT := Rect2(396, 455, 230, 54)
const EXIT_RECT := Rect2(654, 455, 230, 54)
const SEED_BONUS := 6
const BLOOM_BONUS := 12
const ENTRY_PAD := 75.0
var room := ""
var stage: Dictionary
var ground: Array
var portals: Dictionary
var flags: Dictionary
var binding: Node
var progress: Dictionary
var seen: Array
var seeds: Array
var opened: Array
var home := ""
var goal := ""
var target := ""
var view := PAINTER.new()
var scenery_mode:=0
var show_route:=true
var allow_guide:=false
var switch_route:Callable
var fx_shortcut:Callable
var scenery_time:=0.0
var scenery_rate:float:
	get: return float([1.0,0.34,0.0][scenery_mode])
var paint_clock:float:
	get: return time if scenery_mode==0 else (scenery_time if scenery_mode==1 else 0.0)
var scenery := preload("res://maps/lotus/living_land.gd").new()
var _fixtures := Node2D.new()
var chart := CHART.new()
var motor := MOTOR.new()
var painted := TERRACES.new()
var hero := HERO.new()
var archery:=preload("res://bow/archery.gd").new()
var _release_charge := 0.0
var arrows:Array[Dictionary]=[]
var _last_floor:=-1
var music := SOUND.new()
var hero_root := Node2D.new()
var _front := Node2D.new()
var _panels := Node2D.new()
var mode := "travel"
var time := 0.0
var map_time := 0.0
var invulnerable := 0.0
var warp := 0.0
var blocked := 0.0
var intro := 0.0
var fade := 0.0
var note := ""
var focus := ""
var picked := 0
var safe := Vector2.ZERO
var foes: Array[Dictionary] = []
var bursts: Array[Dictionary] = []
var motes: Array[Dictionary] = []
var gate_flash := Vector2.INF
var gate_time := 0.0
var _pending_break := ""
var _bridge_grace_until := -1.0
var _moving := Vector2i.ZERO
var _next := ""
var _start_room := ""
var _pad_repeat := false
var _actions := {"jump":false,"attack":false,"shoot":false,"dash":false,"axe":false,"down":false,"float_held":false}

func configure(map: Node2D, theme: Theme, entrance: String) -> void:
	binding = map.controls
	flags = {"bow":map.has_bow, "axe":map.has_axe, "soul":map.has_soul, "won":map.won}
	goal = "sun" if not flags.bow else ("fire" if not flags.axe else ("soul" if not flags.soul else "summit"))
	if flags.won and map.central_split.opened: goal = ""
	var loaded: Variant = map.world_state.get("lotus_v1", {})
	progress = loaded if loaded is Dictionary else {}
	map.world_state["lotus_v1"] = progress
	seen = _validated(progress.get("seen"),false)
	seeds = _validated(progress.get("seeds"),false)
	opened = _validated(progress.get("opened"),true) if flags.axe else []
	home = entrance if not entrance.is_empty() else String(progress.get("home", "spawn"))
	_start_room = GRAPH.room_by_gate(home)
	if _start_room.is_empty():
		home = "spawn"
		_start_room = "fern"
	var saved_room: Variant = progress.get("room")
	if entrance.is_empty() and saved_room is String and saved_room in seen and not GRAPH.next_hop("fern",saved_room,flags).is_empty():
		_start_room = saved_room
	# Text is laid out at 1280 wide inside a 1920-wide viewport. Its 1.5x
	# local transform was missing from the automatic font raster scale.
	# Keep the extra resolution local to the caves and the route map.
	var panels := Theme.new()
	panels.default_font = _panel_face(theme.default_font)
	panels.set_font(&"font", &"JourneyHeading", _panel_face(theme.get_font(&"font", &"JourneyHeading")))
	view.setup(panels)
	chart.setup(panels)
	_refresh_controls()
	binding.device_changed.connect(_refresh_controls)

static func _panel_face(face: Font) -> Font:
	if not face is SystemFont:
		return face
	var local := face.duplicate() as SystemFont
	local.oversampling = 2.0
	return local

func _validated(values: Variant, links: bool) -> Array:
	var result := []
	if values is Array:
		for value in values:
			if not value is String or value in result: continue
			if links:
				for pair in GRAPH.LINKS:
					if pair[2] == "axe" and GRAPH.between(pair[0],pair[1]) == value:
						result.append(value)
						break
			elif GRAPH.ROOMS.has(value): result.append(value)
	return result

func _refresh_controls(_device := "") -> void:
	view.controls(binding)
	chart.close_key = binding.prompt("map").get_slice(" / ", 0)

func _ready() -> void:
	name = "LotusCaves"
	add_child(scenery)
	_fixtures.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_front.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_fixtures)
	_fixtures.draw.connect(_draw_fixtures)
	add_child(painted)
	add_child(_front)
	_front.draw.connect(_foreground)
	add_child(hero_root)
	hero.traversal_motor = motor
	hero_root.add_child(hero)
	if hero.sprite != null and hero.sprite.material is ShaderMaterial:
		hero.sprite.material.set_shader_parameter("on_trail",true)
	add_child(archery)
	add_child(_panels)
	_panels.draw.connect(_display)
	add_child(music)
	get_viewport().size_changed.connect(_fit)
	_fit()
	_enter(_start_room,Vector2i.ZERO)

func _fit() -> void:
	var area := get_viewport_rect().size
	scale = Vector2.ONE * minf(area.x/SIZE.x,area.y/SIZE.y)
	position = ((area - SIZE*scale)*0.5).round()

func _save() -> void:
	progress["seen"] = seen
	progress["seeds"] = seeds
	progress["opened"] = opened
	progress["home"] = home
	progress["room"] = room
	progress["active"] = true
	changed.emit()

func _pin(value: Array) -> Vector2:
	return Vector2(value[0],value[1])

func point(kind: String) -> Vector2:
	return _pin(stage[kind]) if stage.has(kind) else Vector2.INF

func exit_at(direction: Vector2i) -> Vector2:
	if direction.y != 0: return point("up" if direction.y < 0 else "down")
	var x := 64.0 if direction.x < 0 else 1216.0
	for shelf in ground:
		if shelf[0] <= x and shelf[0]+shelf[2] >= x and shelf[1] >= 500:
			return Vector2(x,shelf[1])
	return Vector2(x,536.0)

func _enter(key: String,from: Vector2i) -> void:
	room = key
	_bridge_grace_until = -1.0
	arrows.clear()
	_cancel_bow()
	stage = PLANS.LAYOUT[key]
	ground = stage.land
	portals = GRAPH.ends(key)
	motor.left_limit = 0.0 if portals.has(Vector2i.LEFT) else 23.0
	motor.right_limit = 1280.0 if portals.has(Vector2i.RIGHT) else 1257.0
	target = GRAPH.next_hop(room,goal,flags) if not goal.is_empty() else ""
	var start: Vector2
	if from != Vector2i.ZERO:
		start = exit_at(from)
		if from.x != 0: start.x += -from.x * 26
	elif stage.has("gate"):
		start = point("gate")
	else:
		var shelf: Array = ground[0]
		start = Vector2(shelf[0]+shelf[2]*0.55,shelf[1])
	motor.reset(start,ground,seeds.size()>=SEED_BONUS)
	motor.facing = -from.x if from.x else (1 if start.x < 640 else -1)
	safe = start
	foes.clear()
	bursts.clear()
	for spot in stage.get("foes",[]):
		foes.append({"origin":_pin(spot), "pos":_pin(spot), "range":spot[2], "gone":false, "hurt":0.0})
	_pending_break = ""
	gate_time = 0.0
	invulnerable = 0.7
	blocked = 0.32
	intro = 3.5
	fade = 0.0
	note = ""
	if room not in seen:
		seen.append(room)
		notice(stage.verse,2.75)
	view.load_region(GRAPH.ROOMS[key].art)
	scenery.paint_land(GRAPH.ROOMS[key].art,key)
	_fixtures.queue_redraw()
	_front.queue_redraw()
	painted.build(key)
	music.region(GRAPH.ROOMS[key].art)
	hero.reset_motion()
	_update_pose(0.0)
	_save()

func _cross(key: String, entering: Vector2i) -> void:
	if warp > 0.0: return
	_cancel_bow()
	warp = 0.40
	_next = key
	_moving = entering
	music.cue("shift")
	_clear()

func _leave(anchor: String) -> void:
	mode = "left"
	_cancel_bow()
	progress["active"] = false
	returned.emit(anchor)

func notice(word: String, seconds := 2.4) -> void:
	note = word
	fade = seconds

func _clear() -> void:
	for action in _actions: _actions[action] = false

func _cancel_bow() -> void:
	archery.cancel()
	_release_charge = 0.0
	hero.set_bow_pose(archery.aim, 0.0, false, false)

func _exit_tree() -> void:
	_cancel_bow()

func _menu(value: String) -> void:
	mode = value
	_cancel_bow()
	picked = 0
	focus = room
	_clear()
	music.set_paused(value != "travel")
	_panels.queue_redraw()

func _notification(what: int) -> void:
	if not is_node_ready(): return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and mode == "travel": _menu("pause")
	elif what == NOTIFICATION_DISABLED or what == NOTIFICATION_PAUSED: _cancel_bow()

func _try_warp() -> void:
	if focus in seen:
		var selected := focus
		_menu("travel")
		if selected != room: _cross(selected,Vector2i.ZERO)

func _select_room(direction: Vector2i) -> void:
	var here: Vector2i = GRAPH.ROOMS[focus].cell
	var cost := INF
	var selected := ""
	for key: String in GRAPH.ROOMS:
		var by: Vector2i = GRAPH.ROOMS[key].cell - here
		var ahead := by.x * direction.x + by.y * direction.y
		if ahead <= 0: continue
		var delta := ahead + absf(by.x * direction.y - by.y * direction.x) * 5.0
		if delta < cost:
			cost = delta
			selected = key
	if not selected.is_empty(): focus = selected

func _input(event: InputEvent) -> void:
	if mode == "left": return
	if mode == "travel" and warp > 0.0:
		if event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_Y and absf(event.axis_value) < 0.26:
			_pad_repeat = false
		return
	if mode=="travel":archery.observe(event)
	if mode=="travel" and event is InputEventKey and event.pressed and not event.echo:
		if fx_shortcut.is_valid() and fx_shortcut.call(event):return
		if event.keycode==KEY_G and allow_guide and switch_route.is_valid() and not (event.ctrl_pressed or event.shift_pressed or event.meta_pressed or event.alt_pressed):
			switch_route.call()
			get_viewport().set_input_as_handled()
			return
	var mouse: Vector2 = (event.position - position) / scale if event is InputEventMouse else Vector2.INF
	if event is InputEventMouseMotion:
		if mode == "map":
			var found: String = chart.at(mouse)
			if not found.is_empty(): focus = found
		elif mode == "pause":
			if PLAY_RECT.has_point(mouse): picked = 0
			elif EXIT_RECT.has_point(mouse): picked = 1
		return
	if event is InputEventJoypadMotion:
		if absf(event.axis_value) > 0.24: binding._set_device("gamepad")
		if mode == "travel" and event.axis == JOY_AXIS_LEFT_Y:
			if absf(event.axis_value) < 0.26: _pad_repeat = false
			elif absf(event.axis_value) > 0.65 and not _pad_repeat:
				_pad_repeat = true
				var dir := Vector2i.DOWN if event.axis_value > 0.0 else Vector2i.UP
				if portals.has(dir) and near(dir): _pass(dir)
		if mode != "travel" and event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			if absf(event.axis_value) < 0.28: _pad_repeat = false
			elif absf(event.axis_value) > 0.6 and not _pad_repeat:
				_pad_repeat = true
				var step := Vector2i.RIGHT if event.axis == JOY_AXIS_LEFT_X else Vector2i.DOWN
				if mode == "map": _select_room(step * (1 if event.axis_value > 0.0 else -1))
				else: picked = 1 - picked
		return
	if not event.is_pressed() or event.is_echo(): return
	get_viewport().set_input_as_handled()
	var key: int = event.keycode if event is InputEventKey else 0
	var button: int = event.button_index if event is InputEventJoypadButton else -1
	var click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	binding._set_device("gamepad" if button >= 0 else "keyboard")
	var back: bool = key in [KEY_ESCAPE,KEY_TAB] or button == JOY_BUTTON_START
	var yes: bool = key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] or button == JOY_BUTTON_A
	if mode == "map":
		if back or button == JOY_BUTTON_B or (not click and event.is_action_pressed("map")) or (click and BACK_RECT.has_point(mouse)):
			_menu("travel")
		elif click:
			var chosen: String = chart.at(mouse)
			if not chosen.is_empty():
				focus = chosen
				_try_warp()
		elif yes:
			_try_warp()
		else:
			var offset := _event_dir(event)
			if offset != Vector2i.ZERO: _select_room(offset)
		return
	if mode == "pause":
		if back or button == JOY_BUTTON_B or (click and PLAY_RECT.has_point(mouse)):
			_menu("travel")
		elif (yes and picked == 1) or (click and EXIT_RECT.has_point(mouse)):
			_leave(home)
		elif yes:
			_menu("travel")
		elif _event_dir(event) != Vector2i.ZERO:
			picked = 1 - picked
		return
	if back or (click and BACK_RECT.has_point(mouse)):
		_menu("pause")
	elif event.is_action_pressed("map") or (click and MAP_RECT.has_point(mouse)):
		_menu("map")
	elif event.is_action_pressed("interact"):
		var crossing:=false
		for dir:Vector2i in portals:
			if near(dir):crossing=true
		if not near_gate() and not crossing and motor.ready_hook>=0:
			_actions.shoot=true
			_cancel_bow()
		else:_interact()
	elif event.is_action_pressed("move_up") or event.is_action_pressed("move_down"):
		var dir := Vector2i.UP if event.is_action_pressed("move_up") else Vector2i.DOWN
		if portals.has(dir) and near(dir): _pass(dir)
	elif event.is_action_pressed("jump"):
		_actions.jump = true
	elif event.is_action_pressed("sprint") or (button == JOY_BUTTON_RIGHT_SHOULDER and view.default_dash):
		_actions.dash = true
	elif event.is_action_pressed("sword") or event.is_action_pressed("sword_pointer"):
		_actions.attack = true
	elif event.is_action_pressed("axe_attack"):
		if flags.axe: _actions.axe = true
		else: notice("须先前往西峰炉庭，铸成开山斧。")
	elif event.is_action_pressed("shoot"):
		if not flags.bow: notice("向东登上栖日台，取后羿弓。")

func _event_dir(event: InputEvent) -> Vector2i:
	if event.is_action_pressed("move_left"): return Vector2i.LEFT
	if event.is_action_pressed("move_right"): return Vector2i.RIGHT
	if event.is_action_pressed("move_up"): return Vector2i.UP
	if event.is_action_pressed("move_down"): return Vector2i.DOWN
	return Vector2i.ZERO

func near(dir: Vector2i) -> bool:
	var offset := exit_at(dir) - motor.pos
	return absf(offset.x) <= (122.0 if dir.x else 65.0) and absf(offset.y) < 105.0

func near_gate() -> bool:
	if motor.floor_id < 0: return false
	# The left landing shelf and the Sun gate share one uninterrupted walkable deck.
	if room=="sun" and motor.floor_id==2 and absf(motor.pos.x-point("gate").x)<=125.0:return true
	return motor.pos.distance_to(point("gate")) <= ENTRY_PAD

func sealed(edge: Dictionary) -> bool:
	return edge.need == "axe" and not opened.has(edge.id)

func locked(edge: Dictionary) -> bool:
	return edge.need != "" and not flags[edge.need]

func _interact() -> void:
	if blocked > 0: return
	if near_gate():
		_leave(GRAPH.ROOMS[room].anchor)
		return
	for dir: Vector2i in portals:
		if near(dir):
			_pass(dir)
			return
	if show_route and not goal.is_empty() and fade <= 0.0 and note != view.return_hint(self):
		notice(view.return_hint(self))

func needs_landing(direction: Vector2i) -> bool:
	return room == "falls" and direction == Vector2i.UP and motor.floor_id < 0

func _pass(dir: Vector2i) -> bool:
	if blocked > 0 or needs_landing(dir): return false
	var edge: Dictionary = portals[dir]
	if not locked(edge) and not sealed(edge):
		_cross(edge.key,-dir)
		return true
	blocked = 0.45
	return false

func _test_edges() -> void:
	var x := motor.pos.x
	var dir := Vector2i.LEFT if x < 640.0 else Vector2i.RIGHT
	var gap := minf(x,1280.0-x)
	if gap > 106.0: return
	if not portals.has(dir): return
	var edge: Dictionary = portals[dir]
	if sealed(edge) or locked(edge):
		if gap < 100.0:
			motor.pos.x = 100.0 if dir.x < 0 else 1180.0
			motor.velocity.x = 0.0
			if near(dir) and blocked <= 0: _pass(dir)
	elif gap < 18.0:
		if near(dir) and _pass(dir): return
		motor.pos.x = 18.0 if dir.x < 0 else 1262.0

func _axe_blow() -> void:
	for dir: Vector2i in portals:
		var edge: Dictionary = portals[dir]
		if not sealed(edge) or not near(dir): continue
		if dir.x and dir.x != motor.facing: continue
		_pending_break = edge.id
		gate_flash = exit_at(dir) - Vector2(0,46)
		return

func _finish_blow() -> void:
	if _pending_break.is_empty(): return
	if motor.pos.distance_to(gate_flash) <= 166.0 and motor.floor_id >= 0:
		opened.append(_pending_break)
		gate_time = 0.65
		_burst(gate_flash,Color("ffb75e"),22)
		music.cue("break")
		notice("朱纹已破  ·  两岸的石径接通了")
		blocked = 0.0
		_save()
	_pending_break = ""

func _collect() -> void:
	if room in seeds or (motor.pos-Vector2(0,39)).distance_squared_to(point("seed")) > 48.0*48.0: return
	seeds.append(room)
	_burst(point("seed"),Color("ffe39c"),18)
	music.cue("seed")
	var word := "金莲子  ·  %d / %d" % [seeds.size(),GRAPH.ROOMS.size()]
	if seeds.size() == SEED_BONUS:
		word = "六瓣初开  ·  古道中可再多跳一次"
		motor.add_jump()
	elif seeds.size() == BLOOM_BONUS:
		word = "十二瓣莲华  ·  古道中冲刺可穿过山灵与荆刺"
	elif seeds.size() == GRAPH.ROOMS.size():
		word = "莲灯圆满  ·  十七座山河，十七盏归家的灯"
	notice(word,3.0)
	_save()

func _burst(at: Vector2, color: Color, count: int) -> void:
	for index in count:
		var unit := Vector2.RIGHT.rotated(TAU * index / count + time)
		bursts.append({"p":at,"v":unit*(48.0+(index*43)%177)-Vector2(0,66),"age":0.0,"color":color})

func _recover(damage: bool) -> void:
	_cancel_bow()
	_bridge_grace_until = -1.0
	arrows.clear()
	_burst(motor.pos-Vector2(0,32),Color("fa8c64"),9)
	motor.reset(safe,ground,seeds.size()>=SEED_BONUS)
	_pending_break = ""
	hero.reset_motion()
	if damage: hero.play_action(&"hurt")
	music.cue("hurt")
	invulnerable = 1.55
	blocked = 0.25
	_burst(safe-Vector2(0,25),Color("a1ffef"),11)

func _hazards(dt: float) -> void:
	if motor.pos.y > 763:
		_recover(false)
		return
	var protected: bool = motor.dash > 0.0 and seeds.size() >= BLOOM_BONUS
	var body := motor.pos - Vector2(0,39)
	var clear := true
	for thorn in stage.get("thorns",[]):
		if motor.pos.x < thorn[0]-23 or motor.pos.x > thorn[0]+thorn[2]+23 or absf(motor.pos.y-thorn[1]) > 32.0: continue
		clear = false
		if invulnerable <= 0 and not protected and motor.pos.x > thorn[0]-7 and motor.pos.x < thorn[0]+thorn[2]+7:
			_recover(true)
			return
	for i in foes.size():
		var foe: Dictionary = foes[i]
		if foe.gone:
			foe.hurt = maxf(0.0,foe.hurt-dt*6.0)
			continue
		foe.pos = foe.origin + Vector2(foe.range*sin(time*1.35+i),11*sin(time*2.65+i))
		var diff: Vector2 = foe.pos - body
		var distance := diff.length()
		var bridge_guard := room == "bridge" and i == 1
		if bridge_guard and _bridge_grace_until < 0.0 and (motor.floor_id == 1 or distance < 43.0):
			_bridge_grace_until = time + 0.55
		var patrol: Vector2 = (body - foe.origin).abs()
		if patrol.x <= foe.range + 58.0 and patrol.y < 69.0: clear = false
		var cutting := motor.swing > 0.115 and motor.swing <= 0.33
		var splitting := motor.heavy > 0.15 and motor.heavy < 0.36
		if (cutting or splitting) and distance < (126.0 if splitting else 104.0) and diff.x * motor.facing > -20.0:
			foe.gone = true
			foe.hurt = 1.0
			_burst(foe.pos,Color("96eace"),13)
			music.cue("hit")
		elif distance < 43.0 and invulnerable <= 0.0 and not protected:
			if bridge_guard and time < _bridge_grace_until: continue
			_recover(true)
			return
	if clear and motor.floor_id >= 0 and invulnerable < 0.75:
		var shelf: Array = ground[motor.floor_id]
		if motor.pos.x > maxf(53,shelf[0]+27) and motor.pos.x < minf(1227,shelf[0]+shelf[2]-27):
			safe = motor.pos

func _physics_process(dt: float) -> void:
	if mode == "left": return
	map_time += dt
	_panels.queue_redraw()
	if mode != "travel": return
	if warp > 0.0:
		var previous := warp
		warp = maxf(0,warp-dt)
		if previous > 0.20 and warp <= 0.20: _enter(_next,_moving)
		return
	time += dt
	invulnerable = maxf(0.0, invulnerable - dt)
	blocked = maxf(0.0, blocked - dt)
	intro = maxf(0.0, intro - dt)
	fade = maxf(0.0, fade - dt)
	gate_time = maxf(0.0, gate_time - dt)
	for i in range(bursts.size()-1,-1,-1):
		var spark: Dictionary = bursts[i]
		spark.age += dt
		spark.p += spark.v*dt
		spark.v.y += 325.0*dt
		if spark.age > 0.58: bursts.remove_at(i)
	var axis := Input.get_axis("move_left","move_right")
	for id in Input.get_connected_joypads():
		var analog := Input.get_joy_axis(id,JOY_AXIS_LEFT_X)
		if absf(analog) > 0.20 and absf(analog) > absf(axis): axis = analog
	_actions.down = Input.is_action_pressed("move_down")
	_actions.float_held = Input.is_action_pressed("jump")
	var prev_heavy := motor.heavy
	motor.step(dt,axis,_actions,ground,stage.get("rings",[]),stage.get("springs",[]),flags.bow,flags.soul)
	if motor.event != "":
		music.cue(motor.event)
		if motor.event == "axe" and motor.floor_id >= 0: _axe_blow()
	if prev_heavy > 0.31 and motor.heavy <= 0.31: _finish_blow()
	_clear()
	_fly(dt)
	_hazards(dt)
	_collect()
	_test_edges()
	_update_pose(dt)
	_fixtures.queue_redraw()
	_front.queue_redraw()

func _fly(dt:float)->void:
	archery.position=motor.pos
	archery.origin=Vector2(0,-66)
	archery.radius=39
	var hurt: bool = hero.sprite != null and hero.sprite.animation == &"hurt"
	var active:bool=flags.bow and motor.tether<0 and motor.swing<=0 and motor.heavy<=0 and not hurt
	var shot:=archery.update_draw(dt,active,motor.facing)
	if archery.drawing or not shot.is_empty():
		if absf(archery.aim.x)>.02:motor.facing=1 if archery.aim.x>0 else -1
	if not shot.is_empty():
		shot.pos=motor.pos+shot.start
		arrows.append(shot)
		_release_charge = shot.q # update_draw resets charge on the firing tick.
		music.cue("sword")
	for i in range(arrows.size()-1,-1,-1):
		var a:=arrows[i]
		var last:Vector2=a.pos
		a.pos+=archery.projected(a.velocity,a.gravity,dt)
		a.velocity.y+=a.gravity*dt
		a.time+=dt
		var consumed:=false
		for foe:Dictionary in foes:
			if foe.gone or not archery.along(last,a.pos,foe.pos,28.0):continue
			foe.gone=true
			foe.hurt=1.0
			_burst(foe.pos,Color("a0e7ff"),13)
			music.cue("hit")
			consumed=true
			break
		if consumed or a.time>2.0 or not Rect2(-50,-580,1380,1360).has_point(a.pos):arrows.remove_at(i)

func _update_pose(dt: float) -> void:
	scenery_time+=dt*scenery_rate
	scenery.follow(paint_clock,640.0+(motor.pos.x-640.0)*scenery_rate,dt if scenery_mode<2 else 0.0)
	# A new draw can begin just before the previous release timer expires.
	var releasing: bool = not archery.drawing and archery.release_time > 0.0
	var active: bool = archery.drawing or releasing
	var facing := float(motor.facing)
	if active:
		# Left-facing art. Keep a vertical shot on its previous side without steering the motor.
		facing = -signf(hero_root.scale.x) if is_zero_approx(archery.aim.x) else signf(archery.aim.x)
	hero_root.position = motor.pos if active else motor.pos.round()
	hero_root.scale = Vector2(-facing,1) * (85.0/410.0)
	hero_root.modulate.a = (0.56 + 0.39*absf(cos(time*12.0)) if scenery_mode==0 else 0.84) if invulnerable > 0.72 else 1.0
	hero.update_motion(motor.floor_id >= 0,motor.velocity.x,motor.velocity.y,false,dt)
	hero.set_bow_pose(archery.aim, _release_charge if releasing else archery.charge, active, releasing)

func _draw() -> void:
	draw_rect(Rect2(-2000,-1500,5280,3720),Color("071a24"))

func _draw_fixtures() -> void:
	view.background(_fixtures,self)

func _foreground() -> void:
	view.foreground(_front,self)
	for a in arrows:archery.render_arrow(_front,a.pos,a.velocity)

func _display() -> void:
	if mode == "map": chart.paint(_panels,room,goal,seen,seeds,opened,flags,focus,map_time)
	else: view.overlay(_panels,self)
