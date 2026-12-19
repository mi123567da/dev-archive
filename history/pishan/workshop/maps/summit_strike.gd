extends Node2D

signal completed

const LIGHT_SECONDS := 0.48
const GOLD := Color("ffbd52")
const CORE := Color("fff2bf")

var _map: Node2D
var _combat: Node2D
var _age := 0.0
var _channel := PackedVector2Array()
var _crack := PackedVector2Array([
	Vector2.ZERO, Vector2(-12, 24), Vector2(3, 31), Vector2(-19, 62),
	Vector2(-9, 75), Vector2(-38, 121), Vector2(-32, 135), Vector2(-61, 203)
])
var _fork := PackedVector2Array([
	Vector2(3, 31), Vector2(40, 45), Vector2(37, 55), Vector2(86, 72), Vector2(111, 104)
])

func configure(host: Node2D) -> void:
	_map = host
	_combat = host.player.weapons_v2
	name = "SummitStrike"
	z_index = 4
	process_physics_priority = int(host.player.process_physics_priority) + 1
	host.add_child(self)
	reset()
	_combat.attack_started.connect(_on_attack_started)

func reset() -> void:
	set_physics_process(false)
	hide()
	_age = 0.0

func _on_attack_started(weapon: String) -> void:
	if weapon == "axe" and not visible and Input.is_action_pressed("axe_attack") and _map.can_strike_summit():
		set_physics_process(true)

func _physics_process(delta: float) -> void:
	if not visible:
		if _combat.selected != "axe" or not _map.can_strike_summit():
			reset()
		elif _combat.phase == "active":
			_impact()
		elif _combat.phase != "windup":
			reset()
		return
	if _map.session_paused or _map.map_open or _map.controls.settings_open or _map.trial_active or _map.player.controls_frozen:
		return
	_age += delta
	if _age >= LIGHT_SECONDS:
		reset()
		completed.emit()
	else:
		queue_redraw()

func _impact() -> void:
	position = _map.player.position + Vector2(48.0 * float(_combat.swing_direction), 0.0)
	var split: Dictionary = _map.map_data.central_split
	var mouth: Vector2 = _map.pixel_to_world(split.top) - position
	var foot: Vector2 = _map.pixel_to_world(split.bottom) - position
	_channel = PackedVector2Array([_crack[1], Vector2(-48, 38), Vector2(-73, 27)])
	for step in range(1, 24):
		var point := Vector2(-73, 27).lerp(mouth, step / 24.0)
		point.y += 17.0 + 14.0 * sin(step * 2.6)
		_channel.append(point)
	_channel.append(mouth)
	for step in range(1, 28):
		var point := mouth.lerp(foot, step / 28.0)
		point.x += 24.0 * sin(step * 2.3)
		_channel.append(point)
	_channel.append(foot)
	show()
	queue_redraw()
	var audio: Node = _map.get_parent().get_node_or_null("AudioBridge")
	if audio != null and audio.has_method("notify_weapon_hit"):
		audio.notify_weapon_hit("axe")

func _draw() -> void:
	var glow := 1.0 - smoothstep(0.25, LIGHT_SECONDS, _age)
	var rise := smoothstep(0.0, 0.16, _age)
	var burst := 1.0 - smoothstep(0.0, 0.15, _age)
	for side in range(-1, 2):
		var tip := Vector2(side * 102.0, -244.0 + absf(side) * 96.0) * (0.18 + rise * 0.82)
		var base := Vector2(side * 28.0, 9)
		var light := Color(GOLD, (0.26 - absf(side) * 0.12) * glow)
		var clear := Color(GOLD, 0.0)
		draw_polygon(PackedVector2Array([base - Vector2(8, 0), base + Vector2(8, 0), tip + Vector2(46, 0), tip - Vector2(46, 0)]),
			PackedColorArray([light, light, clear, clear]))
	_draw_crack(_crack, (_age + 0.016) / 0.11, 4.5, glow)
	_draw_crack(_fork, (_age - 0.016) / 0.13, 1.8, glow)
	_draw_crack(_channel, _age / 0.32, 3.0, glow)
	draw_circle(Vector2.ZERO, 6.0 + 22.0 * (1.0 - burst), Color(GOLD, 0.3 * burst))
	draw_line(Vector2(-75, 0), Vector2(75, 0), Color(CORE, burst), 3.0, true)

func _draw_crack(path: PackedVector2Array, progress: float, width: float, glow: float) -> void:
	if progress <= 0.0:
		return
	var extent := minf(1.0, progress) * (path.size() - 1)
	var last := floori(extent)
	var trace: PackedVector2Array = path.slice(0, last + 1)
	if extent > last:
		trace.append(path[last].lerp(path[last + 1], extent - last))
	draw_polyline(trace, Color(GOLD, 0.15 * glow), width * 4.0, true)
	draw_polyline(trace, Color(GOLD, 0.87 * glow), width * 1.6, true)
	draw_polyline(trace, Color(CORE, glow), width * 0.55, true)
