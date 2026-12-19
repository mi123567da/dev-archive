extends Node
## Observe the existing map/player API. Never change player physics or bindings.
const SERVICE := preload("res://audio_v2/audio_service.gd")
const PANEL := preload("res://audio_v2/volume_panel.gd")
const EAST_LANTERN_EVENT := "east_lantern_lit"
const EAST_LANTERN_SOUND := preload("res://assets/audio_v2/east_lantern_lit.ogg")
const EAST_DROP_PACK := "res://assets/audio_v2/east_drop_bridge.json"
var map: Node
var audio: Node
var settings_path := "user://pishan_audio_v2.json"
var _player: CharacterBody2D
var _last_position := Vector2.ZERO
var _was_floor := false
var _last_velocity := Vector2.ZERO
var _steps := 0.0
var _last_jumps := 0
var _portal_count := 0
var _won := false
var _guardian_health := 5
var _popup: PopupPanel
var _had_bow := false
var _east_peak := false
var _east_lantern_played := false

func configure(target_map: Node) -> void:
	map = target_map

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 100
	assert(is_instance_valid(map), "Call configure(map) before add_child(bridge).")
	audio = SERVICE.new()
	audio.settings_path = settings_path
	add_child(audio)
	_player = map.player
	audio.set_paused(_player.controls_frozen or get_tree().paused)
	_last_position = _player.global_position
	_was_floor = _player.is_on_floor()
	_portal_count = map.portal_transfers
	_won = map.won
	_player.bullet_fired.connect(_on_arrow)
	if _player.has_signal("dash_started"):
		_player.dash_started.connect(func(_direction: int): audio.play_event("dash"))
	_player.interact_requested.connect(func(): audio.play_event("interact"))
	map.trial.player_damaged.connect(func(_health: int): audio.play_event("hurt"))
	map.trial.player_revived.connect(func(): audio.play_event("teleport", true))
	map.trial.completed.connect(func(_state: Dictionary): audio.play_event("victory", true))
	_had_bow = map.has_bow
	map.campaign_changed.connect(_on_campaign_changed)
	# Use the existing SFX pool so pause, scene stop, and exit drain own the cue.
	var lantern_path := EAST_LANTERN_SOUND.resource_path
	audio._streams[lantern_path] = EAST_LANTERN_SOUND
	audio.catalog.assets[EAST_LANTERN_EVENT] = {"path": lantern_path}
	audio.catalog.events[EAST_LANTERN_EVENT] = {
		"assets": [EAST_LANTERN_EVENT], "gain_db": -10.0, "priority": 6, "cooldown": 0.0,
	}
	add_to_group(&"east_lantern_listeners")
	add_to_group(&"crawl_step_listeners")
	_register_east_drop_pack()
	add_to_group(&"east_drop_bridge_audio")
	_build_panel()

func _register_east_drop_pack() -> void:
	var pack: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EAST_DROP_PACK))
	for item in pack.assets.values():
		audio._streams[item.path] = load(item.path)
	audio.catalog.assets.merge(pack.assets)
	audio.catalog.events.merge(pack.events)

## Call once per bridge transition. Restore and repeated contacts should not emit cues.
func on_east_drop_bridge_cue(cue: String) -> bool:
	if cue not in ["chain_snap", "hinge_turn", "ground_contact"]:
		return false
	if get_parent().get("_title_open") == true or get_tree().paused or map.session_paused or _player.controls_frozen:
		return false
	return audio.play_event("east_drop_" + cue)

func on_east_lantern_lit(_world_position: Vector2) -> void:
	# This is a single world objective, with a non-positional confirmation.
	if _east_lantern_played or get_parent().get("_title_open") == true:
		return
	if get_tree().paused or map.session_paused or _player.controls_frozen:
		return
	_east_lantern_played = true
	if not audio.play_event(EAST_LANTERN_EVENT):
		_east_lantern_played = false

func on_crawl_step() -> void:
	if not get_tree().paused and get_parent().get("_title_open") != true:
		audio.play_event("crawl")

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or not is_instance_valid(map):
		return
	_had_bow = map.has_bow
	if get_parent().get("_title_open") == true:
		if _east_lantern_played or not audio.region.is_empty():
			audio.stop_scene()
		_east_lantern_played = false
		_east_peak = false
		audio.set_paused(true)
		return
	audio.set_paused(_player.controls_frozen or get_tree().paused)
	var score_region := _score_region()
	if score_region in ["mountain", "underworld"]:
		audio.suppress_exploration_music()
	audio.set_region(score_region)
	if map.portal_transfers != _portal_count:
		_portal_count = map.portal_transfers
		audio.play_event("teleport")
	if map.won and not _won:
		audio.play_event("victory", true)
	_won = map.won
	var floor_now := _player.is_on_floor()
	var moved := _player.global_position.distance_to(_last_position)
	if not audio.paused and moved < 100.0:
		if floor_now and not _was_floor and _last_velocity.y > 80.0:
			audio.play_event("land")
		if _player.velocity.y < -250.0 and (_last_velocity.y >= -100.0 or _player.jumps_used > _last_jumps):
			audio.play_event("jump")
		if floor_now and absf(_player.velocity.x) > 25.0 and not _player.is_stealth_active():
			_steps += moved
			if _steps >= 100.0:
				_steps = fmod(_steps, 100.0)
				audio.play_event("footstep")
		else:
			_steps = 0.0
	if is_instance_valid(map.trial.guardian):
		var health: int = map.trial.guardian.health
		if map.trial.active and health < _guardian_health:
			audio.play_event("arrow_hit")
		_guardian_health = health
	_was_floor = floor_now
	_last_jumps = _player.jumps_used
	_last_velocity = _player.velocity
	_last_position = _player.global_position

func _on_campaign_changed() -> void:
	# The chapter bridge publishes its restored snapshot after the scene is ready.
	var entry: Node = map.chapter_bridge
	if is_instance_valid(entry) and entry.active and not entry.chapter.has_node("WestForgeAudio"):
		var listener := preload("res://audio_v2/west_forge_audio.gd").new()
		listener.name = "WestForgeAudio"
		listener.audio = audio
		entry.chapter.add_child(listener)
	# Loading a save also sets has_bow, but only gameplay emits campaign_changed.
	var picked_up: bool = map.has_bow and not _had_bow
	_had_bow = map.has_bow
	if picked_up and not map.session_paused and _score_region() in ["foothill", "east_peak"]:
		audio.play_music_cue("bow_acquired")

func _score_region() -> String:
	if map.active_region == "underworld":
		return "underworld"
	if map.trial_active or (is_instance_valid(map.chapter_bridge) and map.chapter_bridge.active):
		return "mountain"
	# Distance to the actual map anchors keeps this independent of map scaling.
	var spawn: Vector2 = map.landmarks.spawn
	var bow: Vector2 = map.landmarks.bow
	var from_spawn := _player.global_position.distance_to(spawn)
	var from_bow := _player.global_position.distance_to(bow)
	var approach := from_spawn / maxf(from_spawn + from_bow, 1.0)
	if approach > 0.62:
		_east_peak = true
	elif approach < 0.48:
		_east_peak = false
	return "east_peak" if _east_peak else "foothill"

func _on_arrow(bullet: Node2D) -> void:
	audio.play_event("bow")
	bullet.body_entered.connect(func(_body: Node2D): audio.play_event("arrow_hit"))

func notify_weapon_hit(weapon: String) -> bool:
	# Integrator calls this only on a confirmed hit, not on raw input.
	if weapon not in ["sword", "axe"]:
		return false
	if weapon == "sword" and is_instance_valid(_player):
		# The three-hit chain gets its own voice per stage.
		var step: int = int(_player.get("sword_combo_step"))
		if step == 3:
			return audio.play_event("sword_combo_3")
		if step == 2:
			return audio.play_event("sword_combo_2")
	return audio.play_event(weapon + "_hit")

func _build_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 160
	add_child(layer)
	var button := Button.new()
	button.text = "声音"
	button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	button.position = Vector2(-112, -60)
	button.custom_minimum_size = Vector2(90, 40)
	layer.add_child(button)
	_popup = PopupPanel.new()
	_popup.title = "声音设置"
	_popup.min_size = Vector2i(410, 390)
	add_child(_popup)
	var margin := MarginContainer.new()
	for edge in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(edge, 22)
	_popup.add_child(margin)
	var panel := PANEL.new()
	panel.configure(audio)
	margin.add_child(panel)
	var close_button := Button.new()
	close_button.text = "关闭"
	close_button.pressed.connect(_popup.hide)
	panel.add_child(close_button)
	button.pressed.connect(func(): _popup.popup_centered())
