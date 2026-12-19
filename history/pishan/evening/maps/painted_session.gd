extends Node2D
## Small campaign shell around the existing painted map.

const MAP_SCENE := preload("res://maps/painted_map.tscn")
const SAVE := preload("res://maps/painted_save.gd")
const PASS_BRIDGE := preload("res://combat/encounters_v2/host_bridge.gd")

@export var save_path := SAVE.DEFAULT_PATH
var map: Node2D
var _layer: CanvasLayer
var _panel: PanelContainer
var _journey_button: Button
var _title_open := true
var _menu_open := false
var _confirming_new := false
var _confirmed_file := ""
var _dialog: ConfirmationDialog
var _save_error: AcceptDialog
const REUNION := preload("res://ui_v2/reunion.gd")
var _ending: REUNION
var _ending_shown := false
var journey_initialized := false
var _save_error_was_paused := false
var _save_error_controls_enabled := true

func _ready() -> void:
	map = MAP_SCENE.instantiate()
	map.name = "PaintedMap"
	add_child(map)
	if map.has_signal("campaign_changed"):
		map.campaign_changed.connect(_on_campaign_changed)
	if map.has_signal("checkpoint_changed"):
		map.checkpoint_changed.connect(_save_current)
	_build_ui()
	_set_paused(true)
	_show_title()

	var audio_bridge := preload("res://audio_v2/painted_audio_bridge.gd").new()
	audio_bridge.name = "AudioBridge"
	audio_bridge.configure(map)
	add_child(audio_bridge)
	if is_instance_valid(map.get("bow_bridge")) and audio_bridge.has_method("on_east_drop_bridge_cue"):
		map.bow_bridge.lock_hit.connect(func(_at: Vector2):
			audio_bridge.on_east_drop_bridge_cue("chain_snap")
			audio_bridge.on_east_drop_bridge_cue("hinge_turn"))
		map.bow_bridge.bridge_settled.connect(func(_at: Vector2):
			audio_bridge.on_east_drop_bridge_cue("ground_contact"))
	map.player.sword_swung.connect(func(hits: int):
		if hits > 0:
			audio_bridge.notify_weapon_hit("sword"))
	map.player.axe_landed.connect(func(_target: Node2D, _damage: int): audio_bridge.notify_weapon_hit("axe"))

func _input(event: InputEvent) -> void:
	if (is_instance_valid(_ending) and _ending.visible) or (is_instance_valid(_save_error) and _save_error.visible):
		return
	if _title_open:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE and _menu_open:
		_toggle_menu()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB and not map.controls.settings_open:
		_toggle_menu()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and get_tree().auto_accept_quit:
		_save_current()

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 150
	add_child(_layer)
	_journey_button = Button.new()
	_journey_button.text = "旅程"
	_journey_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_journey_button.position = Vector2(-116, 18)
	_journey_button.custom_minimum_size = Vector2(96, 40)
	_journey_button.pressed.connect(_toggle_menu)
	var pass_button := Button.new()
	pass_button.text = "山隘守关"
	pass_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	pass_button.position = Vector2(-250, 18)
	pass_button.custom_minimum_size = Vector2(120, 40)
	pass_button.visible = _journey_button.visible
	_layer.add_child(pass_button)
	_journey_button.visibility_changed.connect(func(): pass_button.visible = _journey_button.visible)
	pass_button.pressed.connect(func():
		var room := PASS_BRIDGE.open(self)
		if room == null:
			map._say("取得弓后，在旅程未暂停且未进入其它试炼时可挑战山隘守关。"))
	_layer.add_child(_journey_button)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(360, 300)
	_panel.position = Vector2(-180, -150)
	_layer.add_child(_panel)
	_dialog = ConfirmationDialog.new()
	_dialog.title = "开启新旅程"
	_dialog.dialog_text = "当前旅程进度将被覆盖。要从山脚重新开始吗？"
	_dialog.confirmed.connect(_start_new)
	_dialog.canceled.connect(_cancel_new)
	add_child(_dialog)
	_save_error = AcceptDialog.new()
	_save_error.title = "无法保存"
	_save_error.dialog_text = "进度没有保存成功，请稍后重试。"
	_save_error.visibility_changed.connect(_on_save_error_visibility_changed)
	add_child(_save_error)
	_ending = REUNION.new()
	_ending.visibility_changed.connect(_on_ending_visibility_changed)
	add_child(_ending)

func _on_campaign_changed() -> void:
	var completing: bool = journey_initialized and map.won and not _ending_shown
	var saved := _save_current(not completing)
	if completing:
		_ending_shown = true
		map.controls.set_process_input(false)
		_set_paused(true)
		_ending.present(saved,map.world_state.get("lotus_v1"))

func _on_ending_visibility_changed() -> void:
	if _ending.visible:
		return
	var blocked := _title_open or _menu_open or _save_error.visible
	map.controls.set_process_input(not blocked)
	_set_paused(blocked)
	map.player.suppress_gameplay_actions_once()

func _show_title() -> void:
	_title_open = true
	_menu_open = false
	if map.controls.settings_open:
		map.controls._close_menu()
	map.controls.set_process_input(false)
	_journey_button.hide()
	_panel.show()
	_set_paused(true)
	_fill_panel("劈山", [
		["继续旅程", _continue_game, SAVE.read_save(save_path).ok],
		["新旅程", _confirm_new, true],
		["退出", _quit, true]
	])

func _fill_panel(title: String, entries: Array) -> void:
	for child in _panel.get_children():
		child.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_panel.add_child(box)
	var heading := Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 28)
	box.add_child(heading)
	if title == "劈山":
		var guide := Label.new()
		guide.name = "JourneyGuide"
		guide.text = "寻弓、炉庭铸斧、幽冥寻魂，登顶劈山。\n山脚可练剑；取得弓后可挑战山隘守关。\n弓、剑与斧的按键可在操作设置查看。"
		guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		guide.add_theme_font_size_override("font_size", 16)
		box.add_child(guide)
	var first_enabled := true
	for entry in entries:
		var button := Button.new()
		button.text = entry[0]
		button.custom_minimum_size.y = 46
		button.disabled = not entry[2]
		button.pressed.connect(entry[1])
		box.add_child(button)
		if first_enabled and not button.disabled:
			button.grab_focus.call_deferred()
			first_enabled = false

func _continue_game() -> void:
	var result := SAVE.read_save(save_path)
	if not result.ok:
		_show_title()
		return
	_apply_save(result.data)
	_ending_shown = map.won
	journey_initialized = true
	map.controls.set_process_input(true)
	_title_open = false
	_panel.hide()
	_journey_button.show()
	_set_paused(false)

func _confirm_new() -> void:
	var previous := SAVE.read_save(save_path)
	if previous.get("reason") != "missing":
		_dialog.dialog_text = ("当前旅程进度将被覆盖。要从山脚重新开始吗？" if previous.ok else
			"已有旅程暂时无法读取。另存一份原记录后，再开始新旅程吗？")
		_confirmed_file = FileAccess.get_sha256(save_path)
		_confirming_new = true
		_dialog.popup_centered()
	else:
		_start_new()

func _cancel_new() -> void:
	_confirming_new = false

func _start_new() -> void:
	var previous := SAVE.read_save(save_path)
	if previous.get("reason") != "missing":
		if not _confirming_new: return
		if _confirmed_file != FileAccess.get_sha256(save_path):
			_confirming_new = false
			_confirm_new.call_deferred()
			return
		if not previous.ok:
			var copy := save_path + ".recovered-" + str(Time.get_unix_time_from_system()).replace(".","-")
			if DirAccess.copy_absolute(ProjectSettings.globalize_path(save_path),ProjectSettings.globalize_path(copy)) != OK:
				_confirming_new = false
				_show_save_error()
				return
	_confirming_new = false
	var progress := {"has_bow": false, "has_axe": false, "has_soul": false, "won": false}
	var data := {"progress": progress, "checkpoints": {"mountain": "spawn", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {}}
	if not SAVE.write_save(data, save_path):
		_show_save_error()
		return
	_apply_save(data)
	_ending_shown = false
	journey_initialized = true
	map.controls.set_process_input(true)
	_title_open = false
	_panel.hide()
	_journey_button.show()
	_set_paused(false)

func _apply_save(data: Dictionary) -> void:
	if map.has_method("apply_campaign"):
		map.apply_campaign(data)
		return
	for flag in data.progress:
		map.set(flag, data.progress[flag])
	if map.get("world_state") is Dictionary:
		map.set("world_state", data.world_state.duplicate(true))
	var checkpoints: Dictionary = data.checkpoints
	var dest_region := String(data.get("active_region", "mountain"))
	var region := String(checkpoints.get(dest_region, "spawn" if dest_region == "mountain" else "underworld_portal"))
	map.set("active_region", dest_region)
	var point: Vector2 = map.landmark_position(region)
	map.player.global_position = point + Vector2(0, -2)
	map.player.velocity = Vector2.ZERO
	map.player.can_shoot = bool(data.progress.get("has_bow", false))
	if _has_property(map, "world_state") and data.has("world_state"):
		map.set("world_state", data.world_state.duplicate(true))
	map.set("checkpoint_positions", {"mountain": map.landmark_position(checkpoints.get("mountain", "spawn")) + Vector2(0, -2), "underworld": map.landmark_position(checkpoints.get("underworld", "underworld_portal")) + Vector2(0, -2)})
	map.set("checkpoint_names", {"mountain": checkpoints.get("mountain", "spawn"), "underworld": checkpoints.get("underworld", "underworld_portal")})
	if _has_property(map, "checkpoint_keys"):
		map.set("checkpoint_keys", checkpoints.duplicate(true))
	map.player.reset_air_jumps()
	var camera := map.player.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.reset_smoothing()
	if map.has_method("set_map_open"):
		map.set_map_open(false)

func _save_current(show_error: bool = true) -> bool:
	if not journey_initialized or map == null or not is_instance_valid(map):
		return false
	var progress := {"has_bow": bool(map.get("has_bow")), "has_axe": bool(map.get("has_axe")), "has_soul": bool(map.get("has_soul")), "won": bool(map.get("won"))}
	var checkpoints := {"mountain": "spawn", "underworld": "underworld_portal"}
	var keys: Variant = map.get("checkpoint_keys") if _has_property(map, "checkpoint_keys") else null
	if keys is Dictionary:
		for region in keys:
			if SAVE.REGION_LANDMARKS[region].has(keys[region]):
				checkpoints[region] = keys[region]
	var world_state: Dictionary = map.get("world_state") if _has_property(map, "world_state") and map.get("world_state") is Dictionary else {}
	var ok := SAVE.write_save({"progress": progress, "checkpoints": checkpoints, "active_region": String(map.get("active_region")), "world_state": world_state.duplicate(true)}, save_path)
	if not ok and show_error:
		_show_save_error()
	return ok

func _toggle_menu() -> void:
	if is_instance_valid(map.chapter_bridge) and map.chapter_bridge.active:
		return
	if not journey_initialized or map.controls.settings_open or map.get("map_open"):
		return
	if _menu_open:
		_menu_open = false
		_panel.hide()
		map.controls.set_process_input(true)
		_set_paused(false)
		map.player.suppress_gameplay_actions_once()
		map.controls._suppress_world_input_frame = true
		return
	_menu_open = true
	map.controls.set_process_input(false)
	_set_paused(true)
	_panel.show()
	_fill_panel("旅程", [["继续", _toggle_menu, true], ["保存并返回标题", _save_and_title, true], ["操作设置", _open_settings, true]])

func _save_and_title() -> void:
	if not _save_current():
		return
	_show_title()

func _open_settings() -> void:
	_panel.hide()
	map.controls.set_process_input(true)
	map.controls._open_menu()
	_menu_open = false
	# Existing controls manager owns Esc / Start and its own pause state.
	_set_paused(false)

func _set_paused(paused: bool) -> void:
	if map != null and is_instance_valid(map) and map.has_method("set_session_paused"):
		map.set_session_paused(paused)

func _quit() -> void:
	if journey_initialized and not _save_current():
		return
	get_tree().quit()

func _show_save_error() -> void:
	if is_instance_valid(_save_error) and not _save_error.visible:
		_save_error_was_paused = bool(map.session_paused)
		_save_error_controls_enabled = map.controls.is_processing_input()
		map.controls.set_process_input(false)
		_set_paused(true)
		_save_error.popup_centered()

func _on_save_error_visibility_changed() -> void:
	if _save_error.visible:
		return
	var blocked := _title_open or _menu_open or _ending.visible
	_set_paused(_save_error_was_paused or blocked)
	map.controls.set_process_input(_save_error_controls_enabled and not blocked)
	map.player.suppress_gameplay_actions_once()
	map.controls._suppress_world_input_frame = true

func _has_property(object: Object, property_name: String) -> bool:
	for property in object.get_property_list():
		if String(property.name) == property_name:
			return true
	return false
