extends Node2D
## Review entrance only. None of these fixtures modify campaign progression.
const CAVES := preload("res://maps/lotus/lotus_caves.gd")
const FORGE := preload("res://story/chapter_v2/forge_rescue.tscn")
const GRAPH := preload("res://maps/lotus/veins.gd")
var controls := preload("res://controls_manager.gd").new()
var has_bow := false
var has_axe := false
var has_soul := false
var won := false
var world_state := {}
var central_split := {"opened":false}
var active
var manual := false
var switchboard := preload("res://lab/switchboard.gd").new()

func _ready() -> void:
	controls.settings_path = "user://trail-fixture.cfg"
	add_child(controls)
	add_child(switchboard)

func clear_scene() -> void:
	if is_instance_valid(active):
		remove_child(active)
		active.queue_free()
		active = null

func cave(key: String, unlocked := true) -> Node2D:
	clear_scene()
	has_bow = unlocked
	has_axe = unlocked
	has_soul = unlocked
	world_state = {}
	active = CAVES.new()
	active.configure(self,preload("res://ui_v2/ui_theme.gd").create(),"spawn")
	add_child(active)
	move_child(switchboard,-1)
	if key != "fern": active._enter(key,Vector2i.ZERO)
	if manual: active.returned.connect(_leave_cave,CONNECT_DEFERRED)
	return active

func yard(stage_name := "core_taken") -> Node2D:
	clear_scene()
	active = FORGE.instantiate()
	active.embedded_mode = true
	active.external_controls = controls
	if stage_name != "sealed":
		active.initial_snapshot = {"version":1,"chapter_id":"west_forge_v35","stage":stage_name,"supports":["left","right"],"carrying":false,"hammer_hits":0}
	add_child(active)
	move_child(switchboard,-1)
	if manual:
		active.returned.connect(_back,CONNECT_DEFERRED)
		active.save_label.text = "仅供场景试走，进度留在本次会话"
	return active

func _leave_cave(anchor: String) -> void:
	if anchor == "forge": yard()
	else: cave("fern",false)

func _back() -> void:
	cave("fire")

func review_input(event: InputEvent) -> void:
	if not manual or not event is InputEventKey or not event.pressed or event.echo or controls.settings_open: return
	match event.keycode:
		KEY_F1: cave.call_deferred("fern",false)
		KEY_F2: yard.call_deferred()
		KEY_F3: cave.call_deferred("fire")
		KEY_F4: cave.call_deferred("bridge")
		KEY_F5: cave.call_deferred("pool")
		KEY_F6: yard.call_deferred("sealed")
		KEY_PAGEUP, KEY_PAGEDOWN:
			var rooms := GRAPH.ROOMS.keys()
			var slot: int = rooms.find(active.room) if active is CAVES else 0
			cave.call_deferred(rooms[posmod(slot + (1 if event.keycode == KEY_PAGEDOWN else -1),rooms.size())])
		_: return
	get_viewport().set_input_as_handled()

