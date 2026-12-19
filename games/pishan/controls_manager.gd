extends Node
## Owns the game's configurable controls and the settings overlay.

signal device_changed(device: String)
signal bindings_changed
signal modal_changed(open: bool)

const SETTINGS_PATH := "user://controls.cfg"
const SWORD_POINTER_ACTION := &"sword_pointer"
const ACTIONS := ["move_left", "move_right", "move_up", "move_down", "jump", "interact", "shoot", "map", "sword", "axe_attack", "sprint", "crouch", "slow_walk"]
const ACTION_LABELS := {
	"move_left": "向左", "move_right": "向右", "move_up": "向上", "move_down": "向下",
	"jump": "跳跃", "interact": "互动", "shoot": "射击", "map": "路线图", "sword":"挥剑", "axe_attack":"斧重击", "crouch":"蹲下潜行", "sprint":"短冲 / 疾跑",
	"slow_walk":"慢行（按住）"
}
const DEFAULT_KEYS := {
	"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
	"move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN],
	"jump": [KEY_SPACE], "interact": [KEY_E], "shoot": [KEY_J], "map": [KEY_M], "sword":[KEY_K], "axe_attack":[KEY_V], "crouch":[KEY_SHIFT], "sprint":[KEY_CTRL],
	"slow_walk":[KEY_C]
}
const DEFAULT_BUTTONS := {
	"move_left": [JOY_BUTTON_DPAD_LEFT], "move_right": [JOY_BUTTON_DPAD_RIGHT],
	"move_up": [JOY_BUTTON_DPAD_UP], "move_down": [JOY_BUTTON_DPAD_DOWN],
	"jump": [JOY_BUTTON_A], "interact": [JOY_BUTTON_Y], "shoot": [JOY_BUTTON_X], "map": [JOY_BUTTON_BACK], "sword":[JOY_BUTTON_B], "axe_attack":[JOY_BUTTON_RIGHT_STICK], "crouch":[JOY_BUTTON_LEFT_STICK], "sprint":[],
	"slow_walk":[]
}

var settings_path := SETTINGS_PATH
var settings_open := false
var active_device := "keyboard"
var _suppress_world_input_frame := false
var _keyboard_events: Dictionary = {}
var _joy_events: Dictionary = {}
var _capturing_action := ""
var _capturing_device := ""
var _layer: CanvasLayer
var _panel: PanelContainer
var _status: Label
var _key_buttons: Dictionary = {}
var _joy_buttons: Dictionary = {}

func _ready() -> void:
	_register_defaults()
	_load_bindings()
	_apply_bindings()
	_build_menu()
	_layer.hide()

func prompt(action: String) -> String:
	var bindings: Array = _joy_events.get(action, []) if active_device == "gamepad" else _keyboard_events.get(action, [])
	if bindings.is_empty():
		return "未设置"
	var names: PackedStringArray = []
	for event in bindings:
		names.append(_event_name(event))
	return " / ".join(names)

func consume_world_input_suppression() -> bool:
	var should_suppress := _suppress_world_input_frame
	_suppress_world_input_frame = false
	return should_suppress

func _register_defaults() -> void:
	if not InputMap.has_action(SWORD_POINTER_ACTION):
		InputMap.add_action(SWORD_POINTER_ACTION)
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.24)
		if not _keyboard_events.has(action):
			_keyboard_events[action] = []
			for keycode in DEFAULT_KEYS[action]:
				var key := InputEventKey.new()
				key.physical_keycode = keycode
				_keyboard_events[action].append(key)
			if action == "sword":
				_keyboard_events[action].append(_left_mouse_binding())
		var buttons: Array[InputEvent] = []
		for button_index in DEFAULT_BUTTONS[action]:
			var button := InputEventJoypadButton.new()
			button.button_index = button_index
			buttons.append(button)
		_joy_events[action] = buttons

func _apply_bindings() -> void:
	InputMap.action_erase_events(SWORD_POINTER_ACTION)
	for action in ACTIONS:
		InputMap.action_erase_events(action)
		for event in _keyboard_events[action]:
			# A pointer press can swing only after controls have had a chance to consume it.
			var mapped_action: StringName = SWORD_POINTER_ACTION if action == "sword" and event is InputEventMouseButton else StringName(action)
			InputMap.action_add_event(mapped_action, event)
		for event in _joy_events[action]:
			InputMap.action_add_event(action, event)
		var axis := -1
		var axis_value := 0.0
		match action:
			"move_left":
				axis = JOY_AXIS_LEFT_X
				axis_value = -1.0
			"move_right":
				axis = JOY_AXIS_LEFT_X
				axis_value = 1.0
			"move_up":
				axis = JOY_AXIS_LEFT_Y
				axis_value = -1.0
			"move_down":
				axis = JOY_AXIS_LEFT_Y
				axis_value = 1.0
		if axis >= 0:
			var motion := InputEventJoypadMotion.new()
			motion.axis = axis
			motion.axis_value = axis_value
			InputMap.action_add_event(action, motion)
	# Keep J / pad and add right mouse unless the player explicitly bound it elsewhere.
	var right:=InputEventMouseButton.new()
	right.button_index=MOUSE_BUTTON_RIGHT
	var available:=true
	for act in ACTIONS:
		for key in _keyboard_events[act]:
			if key is InputEventMouseButton and key.button_index==MOUSE_BUTTON_RIGHT:available=false
	if available:InputMap.action_add_event("shoot",right)
	bindings_changed.emit()

func _input(event: InputEvent) -> void:
	if _capturing_action != "":
		if event is InputEventKey and event.pressed and not event.echo:
			_set_device("keyboard")
			if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
				_cancel_capture()
			elif _is_modifier_key(event) and not (_capturing_action == "sprint" and _is_ctrl_key(event)):
				_status.text = "已按住修饰键，请继续按主键；Esc / Start 取消。"
			else:
				_finish_capture(event, "keyboard")
			get_viewport().set_input_as_handled()
			return
		if event is InputEventJoypadButton and event.pressed:
			_set_device("gamepad")
			if event.button_index == JOY_BUTTON_START:
				_cancel_capture()
				_status.text = "已取消改键；Start 保留为设置菜单入口。"
			else:
				_finish_capture(event, "gamepad")
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed:
			_set_device("keyboard")
			_finish_capture(event, "keyboard")
			get_viewport().set_input_as_handled()
			return
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_set_device("keyboard")
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
			_toggle_menu()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed:
		_set_device("keyboard")
	if event is InputEventJoypadButton and event.pressed:
		_set_device("gamepad")
		if event.button_index == JOY_BUTTON_START:
			_toggle_menu()
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= 0.24:
		_set_device("gamepad")

func _set_device(device: String) -> void:
	if active_device == device:
		return
	active_device = device
	device_changed.emit(device)

func _toggle_menu() -> void:
	if settings_open:
		_close_menu()
	else:
		_open_menu()

func _open_menu() -> void:
	settings_open = true
	_layer.show()
	_status.text = "选择动作修改按键；按 Esc / Start 取消捕获。"
	modal_changed.emit(true)
	var first: Button = _key_buttons["move_left"]
	first.grab_focus()

func _close_menu() -> void:
	if _capturing_action != "":
		_cancel_capture()
	settings_open = false
	_layer.hide()
	# A mouse/controller click that closes this modal must not also act in the world.
	for action in ["jump", "interact", "shoot", "sword", SWORD_POINTER_ACTION, "sprint", "map", "move_up", "move_down"]:
		Input.action_release(action)
	_suppress_world_input_frame = true
	for player in get_tree().get_nodes_in_group("player"):
		if player.has_method("suppress_gameplay_actions_once"):
			player.suppress_gameplay_actions_once()
	modal_changed.emit(false)

func _build_menu() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "ControlsSettingsLayer"
	_layer.layer = 100
	add_child(_layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.04, 0.07, 0.72)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(backdrop)
	_panel = PanelContainer.new()
	_panel.name = "ControlsSettingsPanel"
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -360
	_panel.offset_top = -255
	_panel.offset_right = 360
	_panel.offset_bottom = 255
	_panel.custom_minimum_size = Vector2(720, 510)
	_layer.add_child(_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	margin.add_child(column)
	var title := Label.new()
	title.text = "操作设置"
	title.add_theme_font_size_override("font_size", 22)
	column.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 0)
	var controls_scroll := ScrollContainer.new()
	controls_scroll.name = "BindingsScroll"
	controls_scroll.custom_minimum_size = Vector2(0, 300)
	controls_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls_scroll.follow_focus = true
	column.add_child(controls_scroll)
	controls_scroll.add_child(grid)
	for header in ["动作", "键盘 / 鼠标", "手柄"]:
		var label := Label.new()
		label.text = header
		label.add_theme_font_size_override("font_size", 14)
		grid.add_child(label)
	for action in ACTIONS:
		var name_label := Label.new()
		name_label.text = ACTION_LABELS[action]
		name_label.custom_minimum_size.x = 104
		grid.add_child(name_label)
		var key_button := Button.new()
		key_button.custom_minimum_size = Vector2(220, 24)
		key_button.add_theme_font_size_override("font_size", 14)
		key_button.pressed.connect(_begin_capture.bind(action, "keyboard"))
		grid.add_child(key_button)
		_key_buttons[action] = key_button
		var joy_button := Button.new()
		joy_button.custom_minimum_size = Vector2(180, 24)
		joy_button.add_theme_font_size_override("font_size", 14)
		joy_button.pressed.connect(_begin_capture.bind(action, "gamepad"))
		grid.add_child(joy_button)
		_joy_buttons[action] = joy_button
	var movement_note := Label.new()
	movement_note.text = "点一下方向，再按住同向跑步。短按冲刺键短冲，长按并给方向疾跑。"
	movement_note.add_theme_font_size_override("font_size", 13)
	column.add_child(movement_note)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 13)
	_status.custom_minimum_size.y = 20
	column.add_child(_status)
	var actions_row := HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 12)
	column.add_child(actions_row)
	var reset := Button.new()
	reset.text = "恢复默认"
	reset.pressed.connect(_restore_defaults)
	actions_row.add_child(reset)
	var close := Button.new()
	close.text = "完成（Esc / 手柄 Start）"
	close.pressed.connect(_close_menu)
	actions_row.add_child(close)
	_refresh_buttons()

func _begin_capture(action: String, device: String) -> void:
	_capturing_action = action
	_capturing_device = device
	_status.text = "请按下新的" + ("键盘或鼠标按键" if device == "keyboard" else "手柄按钮") + "；按 Esc / Start 取消。"

func _cancel_capture() -> void:
	_capturing_action = ""
	_capturing_device = ""
	_status.text = "没有修改按键。"

func _is_modifier_key(event: InputEventKey) -> bool:
	return event.keycode in [KEY_CTRL, KEY_ALT, KEY_SHIFT, KEY_META] \
		or event.physical_keycode in [KEY_CTRL, KEY_ALT, KEY_SHIFT, KEY_META]

func _is_ctrl_key(event: InputEventKey) -> bool:
	return event.physical_keycode == KEY_CTRL or event.keycode == KEY_CTRL

func _finish_capture(event: InputEvent, device: String) -> void:
	if device != _capturing_device:
		return
	if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START:
		_cancel_capture()
		_status.text = "已取消改键；Start 保留为设置菜单入口。"
		return
	if event is InputEventKey and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		_cancel_capture()
		return
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code == KEY_TAB or code == KEY_F2:
			_status.text = "Tab 用于旅程菜单，F2 用于碰撞调试，请换一个按键；Esc 取消。"
			return
	var map: Dictionary = _keyboard_events if device == "keyboard" else _joy_events
	if event is InputEventKey and _is_ctrl_key(event):
		var ctrl := InputEventKey.new()
		ctrl.physical_keycode = KEY_CTRL
		event = ctrl
	var release_default_pointer := false
	for action in ACTIONS:
		if action == _capturing_action:
			continue
		for existing in map[action]:
			if _same_binding(existing, event):
				if action == "sword" and _has_default_sword_pointer() and event is InputEventMouseButton:
					release_default_pointer = true
					continue
				_status.text = "这个按键已分配给「" + ACTION_LABELS[action] + "」，请换一个。"
				return
	if release_default_pointer:
		_keyboard_events["sword"].pop_back()
	map[_capturing_action] = [event]
	var action_name := _capturing_action
	_capturing_action = ""
	_capturing_device = ""
	_apply_bindings()
	var saved := _save_bindings()
	_refresh_buttons()
	if saved:
		_status.text = "已更新「" + ACTION_LABELS[action_name] + "」并保存。"

func _same_binding(a: InputEvent, b: InputEvent) -> bool:
	if a.get_class() != b.get_class():
		return false
	if a is InputEventKey and b is InputEventKey:
		var a_code: int = a.physical_keycode if a.physical_keycode != 0 else a.keycode
		var b_code: int = b.physical_keycode if b.physical_keycode != 0 else b.keycode
		# Godot's default action queries ignore extra modifiers, so all variants
		# of one base key must remain reserved for the same action.
		return a_code == b_code
	if a is InputEventMouseButton and b is InputEventMouseButton:
		# The default action query also ignores modifiers on mouse events.
		return a.button_index == b.button_index
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return a.button_index == b.button_index
	return false

func _restore_defaults() -> void:
	_keyboard_events.clear()
	_joy_events.clear()
	_register_defaults()
	_apply_bindings()
	var saved := _save_bindings()
	_refresh_buttons()
	if saved:
		_status.text = "已恢复默认操作并保存。"

func _refresh_buttons() -> void:
	for action in ACTIONS:
		(_key_buttons[action] as Button).text = _events_name(_keyboard_events[action])
		(_joy_buttons[action] as Button).text = _events_name(_joy_events[action])

func _events_name(events: Array) -> String:
	if events.is_empty():
		return "未设置"
	var names: PackedStringArray = []
	for event in events:
		names.append(_event_name(event))
	return " / ".join(names)

func _event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var keycode: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		var key_labels := {
			KEY_SPACE: "空格", KEY_LEFT: "←", KEY_RIGHT: "→", KEY_UP: "↑", KEY_DOWN: "↓",
			KEY_ESCAPE: "Esc", KEY_ENTER: "回车", KEY_TAB: "Tab", KEY_CTRL: "Ctrl"
		}
		var key_label: String
		if key_labels.has(keycode):
			key_label = String(key_labels[keycode])
		else:
			key_label = OS.get_keycode_string(keycode)
		var modifiers: PackedStringArray = []
		if event.ctrl_pressed:
			modifiers.append("Ctrl")
		if event.alt_pressed:
			modifiers.append("Alt")
		if event.shift_pressed:
			modifiers.append("Shift")
		if event.meta_pressed:
			modifiers.append("Meta")
		if modifiers.is_empty():
			return key_label
		modifiers.append(key_label)
		return "+".join(modifiers)
	if event is InputEventMouseButton:
		var mouse_labels := {
			MOUSE_BUTTON_LEFT: "鼠标左键", MOUSE_BUTTON_RIGHT: "鼠标右键",
			MOUSE_BUTTON_MIDDLE: "鼠标中键", MOUSE_BUTTON_WHEEL_UP: "滚轮上", MOUSE_BUTTON_WHEEL_DOWN: "滚轮下"
		}
		var mouse_label := String(mouse_labels.get(event.button_index, event.as_text()))
		var modifiers: PackedStringArray = []
		if event.ctrl_pressed:
			modifiers.append("Ctrl")
		if event.alt_pressed:
			modifiers.append("Alt")
		if event.shift_pressed:
			modifiers.append("Shift")
		if event.meta_pressed:
			modifiers.append("Meta")
		if modifiers.is_empty():
			return mouse_label
		modifiers.append(mouse_label)
		return "+".join(modifiers)
	if event is InputEventJoypadButton:
		var button_names := {
			JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
			JOY_BUTTON_DPAD_UP: "十字键上", JOY_BUTTON_DPAD_DOWN: "十字键下",
			JOY_BUTTON_DPAD_LEFT: "十字键左", JOY_BUTTON_DPAD_RIGHT: "十字键右",
			JOY_BUTTON_BACK: "Back", JOY_BUTTON_START: "Start",
			JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
			JOY_BUTTON_LEFT_STICK: "左摇杆按下", JOY_BUTTON_RIGHT_STICK: "右摇杆按下"
		}
		return String(button_names.get(event.button_index, "手柄按钮 " + str(event.button_index)))
	return event.as_text()

func _save_bindings() -> bool:
	var config := ConfigFile.new()
	config.set_value("controls", "has_pointer_defaults", true)
	for action in ACTIONS:
		config.set_value("keyboard", action, _encode_events(_keyboard_events[action]))
		config.set_value("gamepad", action, _encode_events(_joy_events[action]))
	var error := config.save(settings_path)
	if error != OK:
		_status.text = "设置已生效，但保存失败（" + error_string(error) + "）。"
		return false
	return true

func _load_bindings() -> void:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return
	var loaded_keyboard: Dictionary = {}
	var loaded_joy: Dictionary = {}
	for action in ACTIONS:
		if action == "sprint" or action == "slow_walk":
			continue
		var keys: Array = _decode_events(config.get_value("keyboard", action, []), "keyboard")
		var buttons: Array = _decode_events(config.get_value("gamepad", action, []), "gamepad")
		if action not in ["sword", "axe_attack", "crouch"] and (keys.is_empty() or buttons.is_empty()):
			return
		loaded_keyboard[action] = keys
		loaded_joy[action] = buttons
	for action in ["sword", "axe_attack"]:
		if not config.has_section_key("keyboard", action):
			loaded_keyboard[action] = _free_sword_binding(loaded_keyboard, false, action == "axe_attack")
		if not config.has_section_key("gamepad", action):
			loaded_joy[action] = _free_sword_binding(loaded_joy, true, action == "axe_attack")
	# Old files only had K. Add the new optional mouse shortcut when it is free.
	var sword_keys: Array = loaded_keyboard["sword"]
	var missing_sword := not config.has_section_key("keyboard", "sword")
	var old_default := not bool(config.get_value("controls", "has_pointer_defaults", false)) and _is_default_sword_key(sword_keys)
	var pointer := _left_mouse_binding()
	if (missing_sword or old_default) and _binding_is_free(loaded_keyboard, pointer):
		sword_keys.append(pointer)
	var ctrl := InputEventKey.new()
	ctrl.physical_keycode = KEY_CTRL
	var sprint_keys := _decode_events(config.get_value("keyboard", "sprint", []), "keyboard")
	if not config.has_section_key("keyboard", "sprint") and _binding_is_free(loaded_keyboard, ctrl):
		sprint_keys.append(ctrl)
	loaded_keyboard["sprint"] = sprint_keys
	loaded_joy["sprint"] = _decode_events(config.get_value("gamepad", "sprint", []), "gamepad")
	if not config.has_section_key("keyboard","crouch"):
		for code in [KEY_SHIFT, KEY_C, KEY_Z, KEY_X]:
			var key := InputEventKey.new()
			key.physical_keycode = code
			if _binding_is_free(loaded_keyboard,key):
				loaded_keyboard.crouch = [key]
				break
	if not config.has_section_key("gamepad","crouch"):
		for code in [JOY_BUTTON_LEFT_STICK,JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			var button := InputEventJoypadButton.new()
			button.button_index = code
			if _binding_is_free(loaded_joy,button):
				loaded_joy.crouch = [button]
				break
	var walk_keys := _decode_events(config.get_value("keyboard", "slow_walk", []), "keyboard")
	if not config.has_section_key("keyboard", "slow_walk"):
		var key := InputEventKey.new()
		key.physical_keycode = DEFAULT_KEYS.slow_walk[0]
		walk_keys.append(key)
	var walk_buttons := _decode_events(config.get_value("gamepad", "slow_walk", []), "gamepad")
	loaded_keyboard.slow_walk = walk_keys.filter(func(event): return _binding_is_free(loaded_keyboard, event))
	loaded_joy.slow_walk = walk_buttons.filter(func(event): return _binding_is_free(loaded_joy, event))
	_keyboard_events = loaded_keyboard
	_joy_events = loaded_joy

func _left_mouse_binding() -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	return event

func _has_default_sword_pointer() -> bool:
	var keys: Array = _keyboard_events["sword"]
	return keys.size() == 2 and _is_default_sword_key([keys[0]]) and keys[1].is_match(_left_mouse_binding(), true)

func _is_default_sword_key(keys: Array) -> bool:
	if keys.size() != 1 or not keys[0] is InputEventKey:
		return false
	var key: InputEventKey = keys[0]
	var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
	return code == KEY_K and key.get_modifiers_mask() == 0

func _binding_is_free(existing: Dictionary, candidate: InputEvent) -> bool:
	for bindings in existing.values():
		for event in bindings:
			if _same_binding(candidate, event):
				return false
	return true

func _free_sword_binding(existing: Dictionary, joy: bool, axe: bool = false) -> Array:
	var candidates: Array
	if axe:
		candidates = [JOY_BUTTON_RIGHT_STICK,JOY_BUTTON_LEFT_STICK,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_B] if joy else [KEY_V,KEY_U,KEY_I,KEY_O,KEY_P,KEY_G,KEY_T,KEY_Y,KEY_L,KEY_K]
	else:
		candidates = [JOY_BUTTON_B,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_STICK,JOY_BUTTON_LEFT_STICK] if joy else [KEY_K,KEY_L,KEY_F,KEY_H,KEY_U,KEY_I,KEY_O,KEY_P,KEY_G,KEY_T,KEY_Y]
	for code in candidates:
		var candidate: InputEvent
		if joy:
			candidate = InputEventJoypadButton.new()
			candidate.button_index = code
		else:
			candidate = InputEventKey.new()
			candidate.physical_keycode = code
		if _binding_is_free(existing, candidate):
			return [candidate]
	return [] # Explicitly unbound is safer than stealing an existing control.

func _encode_events(events: Array) -> Array[Dictionary]:
	var encoded: Array[Dictionary] = []
	for event in events:
		if event is InputEventKey:
			encoded.append({"type": "key", "physical": event.physical_keycode, "key": event.keycode, "ctrl": event.ctrl_pressed, "alt": event.alt_pressed, "shift": event.shift_pressed, "meta": event.meta_pressed})
		elif event is InputEventMouseButton:
			encoded.append({"type": "mouse", "button": event.button_index, "ctrl": event.ctrl_pressed, "alt": event.alt_pressed, "shift": event.shift_pressed, "meta": event.meta_pressed})
		elif event is InputEventJoypadButton:
			encoded.append({"type": "joy", "button": event.button_index})
	return encoded

func _decode_events(values: Variant, device: String) -> Array:
	var result: Array = []
	if not values is Array:
		return result
	for value in values:
		if not value is Dictionary:
			continue
		if device == "keyboard" and value.get("type", "") == "key":
			var key := InputEventKey.new()
			key.physical_keycode = int(value.get("physical", 0))
			key.keycode = int(value.get("key", 0))
			key.ctrl_pressed = bool(value.get("ctrl", false))
			key.alt_pressed = bool(value.get("alt", false))
			key.shift_pressed = bool(value.get("shift", false))
			key.meta_pressed = bool(value.get("meta", false))
			if key.physical_keycode != 0 or key.keycode != 0:
				result.append(key)
		elif device == "keyboard" and value.get("type", "") == "mouse":
			var mouse := InputEventMouseButton.new()
			mouse.button_index = int(value.get("button", 0))
			mouse.ctrl_pressed = bool(value.get("ctrl", false))
			mouse.alt_pressed = bool(value.get("alt", false))
			mouse.shift_pressed = bool(value.get("shift", false))
			mouse.meta_pressed = bool(value.get("meta", false))
			result.append(mouse)
		elif device == "gamepad" and value.get("type", "") == "joy":
			var joy := InputEventJoypadButton.new()
			joy.button_index = int(value.get("button", -1))
			if joy.button_index >= 0:
				result.append(joy)
	return result
