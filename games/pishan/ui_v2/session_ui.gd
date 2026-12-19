extends "res://maps/painted_session.gd"
## Presentation adapter over the current campaign session; gameplay stays in its owner.
const UI_THEME := preload("res://ui_v2/ui_theme.gd")
const TRAIL_GUIDE := preload("res://ui_v2/trail_guide.gd")
const INTRO_DURATION := 8.0

var page := "title"
var page_stack: Array[String] = []
var ui_root: Control
var gray_view := preload("res://ui_v2/gray_view.gd").new()
var shade: ColorRect
var body: VBoxContainer
var menu_column: VBoxContainer
var scroll: ScrollContainer
var footer: Label
var heading: Label
var summary: Label
var status: Label
var hud: PanelContainer
var hud_task: Label
var _bow_support := ""
var hud_help: Label
var hud_hint: Label
var hud_guide: Label
var trail_guide := TRAIL_GUIDE.new()
var _guide_button: Button
var _guide_enabled := true
var scenery_mode := 0
const SCENERY_NAMES:=["常景","弱动效","静景"]

func _set_scenery(mode:int) -> void:
	scenery_mode=clampi(mode,0,2)
	map.hd_art.scenery_mode=scenery_mode
	trail_guide.scenery_mode=scenery_mode
	map.player.motion_feedback.detail=scenery_mode
	if map.trail_sky.is_inside_tree():
		map.trail_sky.scenery_mode=scenery_mode
		map.trail_sky.set_low(map.trail_sky.low_fx)
	if is_instance_valid(_cave):
		_cave.scenery_mode=scenery_mode
		_cave.view.wisps.level=scenery_mode
		_cave._panels.queue_redraw()
	if page=="game": _update_hud()

func _scenery_shortcut(e:InputEvent) -> bool:
	if not (e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_F9): return false
	if e.alt_pressed or e.shift_pressed or e.ctrl_pressed or e.meta_pressed: return false
	for entries: Array in map.controls._keyboard_events.values():
		for binding in entries:
			if binding is InputEventKey and (binding.keycode==KEY_F9 or binding.physical_keycode==KEY_F9):return false
	_set_scenery((scenery_mode+1)%3)
	get_viewport().set_input_as_handled()
	return true

func _sync_cave_guide() -> void:
	_guide_enabled = not _guide_enabled
	_cave.show_route=_guide_enabled
	_cave._panels.queue_redraw()

var _guide_key_free := true
var _ui_scale := 1.0
var trial_life: Label
var focus_buttons: Array[Button] = []
var binding_buttons: Dictionary = {}
var map_host: Control
var map_toolbar: HBoxContainer
var _release_guard := false
var _axis_latched := false
var _hud_elapsed := 0.0
var _hud_queued := false
var _hud_waiting_for_release := false
var _intro_remaining := 0.0
var _saved_focus: Dictionary = {}
var pass_button: Button
var audio_button: Button
var audio_panel: VBoxContainer
var audio_focus: Array[Control] = []
var _audio_once: Button
var _audio_popup: PopupPanel
var _chapter_was_active := false
var _pending_pass := false
var _owns_window_close := false
var landscape: Control
var wordmark: Control
const LOTUS_ANCHORS := ["spawn","bow","forge","underworld_portal","soul","summit"]
var _cave: Node2D
var _lotus_key_free := true
var _screen_free := true
var _screen_button: Button
var _last_window_mode := Window.MODE_WINDOWED
var _duel: Node2D
var _gallery: Node2D
var _satchel: Node2D
var _pass_controls: Node
var _duel_from := ""
var _exiting := false

func _resumes_cave(state: Variant) -> bool:
	return state is Dictionary and state.get("active") is bool and state.active and state.get("home") in LOTUS_ANCHORS

func _lotus_anchor() -> String:
	if map.trial_active or _chapter_active() or not journey_initialized:
		return ""
	var key: String = map.nearby_landmark()
	if key == "upper_portal": key = "spawn"
	return key if key in LOTUS_ANCHORS else ""

func _lotus_label() -> String:
	var progress: Variant = map.world_state.get("lotus_v1")
	if progress is Dictionary and progress.get("seen") is Array:
		return "莲灯古道  ·  已踏足 %d / 17" % progress.seen.size()
	return "莲灯古道  ·  探索山腹"

func _lotus_start() -> void:
	var key := _lotus_anchor()
	if not key.is_empty(): _open_lotus(key)

func _open_lotus(key: String) -> void:
	page = "lotus"
	_panel.hide()
	_menu_open = false
	_release_guard = false
	_sync_pause()
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null: owner.release_focus()
	_cave = preload("res://maps/lotus/lotus_caves.gd").new()
	_cave.scenery_mode=scenery_mode
	_cave.view.wisps.level=scenery_mode
	_cave.show_route=_guide_enabled
	_cave.fx_shortcut=_scenery_shortcut
	_cave.allow_guide=_guide_key_free
	_cave.switch_route=_sync_cave_guide
	_cave.configure(map,ui_root.theme,key)
	_cave.changed.connect(_save_caves)
	_cave.returned.connect(_return_lotus,CONNECT_ONE_SHOT)
	ui_root.add_child(_cave)

func _save_caves() -> void:
	if not _save_current(false): _cave.notice("保存失败，检查磁盘空间后再进入下一处。",5.0)

func _return_lotus(anchor: String) -> void:
	_cave.hide()
	_cave.queue_free()
	_cave = null
	map.return_to_landmark(anchor)
	_enter_game()
	_save_current()

func _ready() -> void:
	super._ready()
	var launch:=OS.get_cmdline_user_args()
	_set_scenery(2 if "--scenery=off" in launch else (1 if "--scenery=low" in launch else 0))
	var bridge := get_node("AudioBridge")
	_audio_popup = bridge._popup
	_audio_popup.visibility_changed.connect(_dialog_changed)
	for layer in bridge.get_children():
		if layer is CanvasLayer:
			for child in layer.get_children():
				if child is Button and child.text == "声音":
					audio_button = child
					for connection in audio_button.pressed.get_connections():
						audio_button.pressed.disconnect(connection.callable)
					audio_button.reparent(ui_root)
					audio_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
					audio_button.pressed.connect(_open_audio)
	_layout()
	_sync_pause()
	ui_root.add_child(gray_view)
	gray_view.configure(self)
	gray_view.enabled = "--gray" in launch
	get_window().window_input.connect(_window_input)
	var tree := get_tree()
	if tree.current_scene == self and tree.auto_accept_quit:
		_owns_window_close = true
		tree.auto_accept_quit = false
		tree.root.close_requested.connect(_quit)

func _window_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode==KEY_F3 and event.pressed and not event.echo and not (event.ctrl_pressed or event.shift_pressed or event.alt_pressed or event.meta_pressed):
		if page in ["game","lotus"] and not map.controls.settings_open and map.controls._capturing_action=="":
			for bindings:Array in map.controls._keyboard_events.values():
				for entry in bindings:
					if entry is InputEventKey and (entry.keycode==KEY_F3 or entry.physical_keycode==KEY_F3):return
			gray_view.toggle()
			get_window().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11): return
	if not _screen_free or event.is_command_or_control_pressed() or event.alt_pressed or event.shift_pressed: return
	var active: Node = _pass_controls if is_instance_valid(_pass_controls) else map.controls
	if active._capturing_action != "": return
	get_window().set_input_as_handled()
	_switch_window()

func _fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]

func _window_title() -> String:
	return ("切换到窗口" if _fullscreen() else "切换到全屏") + ("    F11" if _screen_free else "")

func _switch_window() -> void:
	var window := get_window()
	if _fullscreen():
		window.mode = _last_window_mode
	else:
		_last_window_mode = window.mode
		window.mode = Window.MODE_FULLSCREEN
	if is_instance_valid(_screen_button): _screen_button.text = _window_title()

func _exit_tree() -> void:
	if _owns_window_close:
		var tree := get_tree()
		tree.root.close_requested.disconnect(_quit)
		tree.auto_accept_quit = true

func _quit() -> void:
	if _exiting or (journey_initialized and not _save_current()):
		return
	_quit_after_audio()

func _quit_after_audio() -> void:
	if _exiting:
		return
	var tree := get_tree()
	await prepare_exit()
	tree.quit()

func prepare_exit() -> void:
	_exiting = true
	set_process(false)
	set_process_input(false)
	var bridge := get_node("AudioBridge")
	bridge.set_physics_process(false)
	await bridge.audio.drain_for_exit()

func _chapter_active() -> bool:
	return is_instance_valid(map.chapter_bridge) and map.chapter_bridge.active

func _open_satchel() -> void:
	_remember_focus()
	page = "satchel"
	_panel.hide()
	_sync_pause()
	_satchel = preload("res://ui_v2/keepsakes.gd").new()
	_satchel.configure(map)
	_satchel.closed.connect(_leave_satchel, CONNECT_ONE_SHOT)
	ui_root.add_child(_satchel)

func _leave_satchel() -> void:
	_satchel.hide()
	_satchel.queue_free()
	_satchel = null
	page = "journey"
	_render_journey()
	_sync_pause()

func _open_gallery() -> void:
	_remember_focus()
	page = "gallery"
	_panel.hide()
	_sync_pause()
	_gallery = preload("res://ui_v2/gallery.gd").new()
	_gallery.closed.connect(_leave_gallery,CONNECT_ONE_SHOT)
	ui_root.add_child(_gallery)

func _leave_gallery() -> void:
	_gallery.hide()
	_gallery.queue_free()
	_gallery = null
	_show_title()

func _open_duel() -> void:
	if page not in ["title", "journey"] or (map.trial_active and page == "journey"):
		return
	_remember_focus()
	_duel_from = page
	page = "duel"
	_panel.hide()
	_sync_pause()
	_duel = preload("res://combat/kui_duel.gd").new()
	_duel.setup(map.controls, ui_root.theme, save_path.get_basename() + "_kui.cfg")
	_duel.left.connect(_close_duel, CONNECT_ONE_SHOT)
	ui_root.add_child(_duel)

func _close_duel() -> void:
	_duel.hide()
	_duel.queue_free()
	_duel = null
	_begin_release_guard()
	if _duel_from == "title":
		_show_title()
	else:
		page = "journey"
		_render_journey()
		_sync_pause()

func _open_pass() -> void:
	if not map.has_bow or map.trial_active or _chapter_active() or _release_guard:
		return
	# A is also jump: keep the world frozen until the confirming button is released.
	_pending_pass = true
	_enter_game()
	if not _release_guard:
		_pending_pass = false
		_launch_pass()

func _launch_pass() -> void:
	var room: Node2D = PASS_BRIDGE.open(self)
	if is_instance_valid(room):
		trail_guide.clear()
		_pass_controls = room.controls
		room.tree_exited.connect(_returned_from_pass, CONNECT_ONE_SHOT)

func _returned_from_pass() -> void:
	_begin_release_guard()
	_sync_pause()

func _open_audio() -> void:
	if _chapter_active():
		return
	_remember_focus()
	page_stack.append(page)
	page = "audio"
	_panel.show()
	_fill_panel("声音设置", [])
	summary.text = "音量立即生效；返回时自动保存。"
	audio_panel = preload("res://audio_v2/volume_panel.gd").new()
	audio_panel.configure(get_node("AudioBridge").audio)
	body.add_child(audio_panel)
	# The outer page already supplies its heading and fixed navigation footer.
	audio_panel.get_child(0).hide()
	audio_panel.status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	audio_focus.clear()
	for channel in ["master", "music", "sfx"]:
		audio_focus.append(audio_panel.sliders[channel])
	audio_focus.append(audio_panel.mute)
	for child in audio_panel.get_children():
		if child is Button and child != audio_panel.mute:
			audio_focus.append(child)
	audio_focus.append(_button("完成并返回", _back))
	for control in audio_focus:
		control.focus_entered.connect(func(): scroll.ensure_control_visible.call_deferred(control))
	_focus_audio.call_deferred()
	_sync_pause()

func _focus_audio() -> void:
	if page == "audio" and not audio_focus.is_empty():
		audio_focus[0].grab_focus()

func _navigate_audio(event: InputEvent) -> bool:
	var step := 0
	if event is InputEventJoypadMotion:
		if event.axis != JOY_AXIS_LEFT_Y:
			return true
		if absf(event.axis_value) < 0.3:
			_axis_latched = false
		elif not _axis_latched and absf(event.axis_value) > 0.6:
			step = 1 if event.axis_value > 0 else -1
			_axis_latched = true
	elif event.is_pressed() and not event.is_echo():
		var owner := get_viewport().gui_get_focus_owner()
		if event.is_action_pressed("ui_down"):
			step = 1
		elif event.is_action_pressed("ui_up"):
			step = -1
		elif event is InputEventKey and event.keycode == KEY_TAB:
			step = -1 if event.shift_pressed else 1
		elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
			if owner is Slider:
				owner.value += 5 * (1 if event.is_action_pressed("ui_right") else -1)
			return true
		elif event.is_action_pressed("ui_accept") or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A):
			if owner is CheckButton:
				owner.button_pressed = not owner.button_pressed
			elif owner is Button:
				owner.pressed.emit()
			return true
	if step != 0:
		var index := audio_focus.find(get_viewport().gui_get_focus_owner())
		audio_focus[posmod(index + step, audio_focus.size())].grab_focus()
		return true
	return false

func _build_ui() -> void:
	super._build_ui()
	ui_root = Control.new()
	ui_root.name = "ChineseUI"
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.theme = UI_THEME.create()
	_layer.add_child(ui_root)
	shade = ColorRect.new()
	shade.color = Color(0.015, 0.035, 0.055, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.add_child(shade)
	landscape = preload("res://ui_v2/title_landscape.gd").new()
	landscape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(landscape)
	landscape.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for child in _layer.get_children():
		if child is Button and child.text == "山隘守关":
			pass_button = child
			for connection in pass_button.pressed.get_connections():
				pass_button.pressed.disconnect(connection.callable)
			pass_button.reparent(ui_root)
			pass_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
			pass_button.pressed.connect(_open_pass)
	map_host = Control.new()
	map_host.name = "MapPresentation"
	map_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(map_host)
	map.overview_panel.reparent(map_host)
	map_toolbar = HBoxContainer.new()
	map_toolbar.add_theme_constant_override("separation", 10)
	ui_root.add_child(map_toolbar)
	for entry in [["返回", _back], ["操作设置", _open_settings]]:
		var button := Button.new()
		button.text = entry[0]
		button.custom_minimum_size = Vector2(114, 44)
		button.pressed.connect(entry[1])
		map_toolbar.add_child(button)
	_panel.reparent(ui_root)
	_panel.custom_minimum_size = Vector2.ZERO
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_journey_button.reparent(ui_root)
	_journey_button.text = "旅程 · Tab"
	_journey_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map.add_child(trail_guide)
	_build_hud_v2()
	map.get_node("PaintedMapHUD").hide()
	map.set_process_input(false)
	map.controls.set_process_input(false)
	map.controls.bindings_changed.connect(_refresh_bindings)
	map.controls.device_changed.connect(_device_changed)
	map.trial_prompt_changed.connect(_queue_hud)
	_refresh_bindings()
	get_viewport().size_changed.connect(_layout)
	_dialog.ok_button_text = "覆盖并开始"
	_dialog.cancel_button_text = "保留原旅程"
	_save_error.ok_button_text = "返回"
	_dialog.visibility_changed.connect(_dialog_changed)
	_save_error.visibility_changed.connect(_dialog_changed)
	_dialog.canceled.connect(func(): _confirming_new = false)
	_layout()

func _build_hud_v2() -> void:
	hud = PanelContainer.new()
	hud.name = "JourneyHUD"
	map.camera.lantern_hud = hud
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(hud)
	# Refit after newly visible labels wrap at their final width.
	hud.minimum_size_changed.connect(_fit_hud, CONNECT_DEFERRED)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(box)
	box.add_theme_constant_override("separation", 3)
	var style := UI_THEME.panel(Color(0.022, 0.059, 0.104, 0.78), Color("ddb97c"))
	style.set_border_width_all(0)
	style.border_width_left = 3
	style.set_corner_radius_all(2)
	style.corner_radius_bottom_right = 19
	style.shadow_size = 4
	style.shadow_color = Color("020b193f")
	style.content_margin_left = 15
	style.content_margin_right = 13
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	hud.add_theme_stylebox_override("panel", style)
	hud_task = _text(box, "", 21)
	hud_task.theme_type_variation = &"JourneyHeading"
	hud_task.add_theme_color_override("font_color", Color("fff0c8"))
	trial_life = _text(box, "", 18)
	hud_hint = _text(box, "", 18)
	hud_hint.add_theme_color_override("font_color", Color("ffdc94"))
	var shortcuts := HBoxContainer.new()
	shortcuts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shortcuts.add_theme_constant_override("separation", 16)
	box.add_child(shortcuts)
	hud_help = _text(shortcuts, "", 16)
	hud_help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_help.add_theme_color_override("font_color", Color("c2d9de"))
	hud_guide = _text(shortcuts, "", 16)
	hud_guide.autowrap_mode = TextServer.AUTOWRAP_OFF
	hud_guide.add_theme_color_override("font_color", Color("f7d997"))

func _text(parent: Node, value: String, font_size: int = 20) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _fill_panel(title: String, entries: Array) -> void:
	for child in _panel.get_children():
		_panel.remove_child(child)
		child.queue_free()
	focus_buttons.clear()
	binding_buttons.clear()
	if page == "title":
		var clear := StyleBoxEmpty.new()
		clear.content_margin_left = 8.0
		clear.content_margin_right = 8.0
		_panel.add_theme_stylebox_override("panel", clear)
	else:
		_panel.remove_theme_stylebox_override("panel")
	menu_column = VBoxContainer.new()
	menu_column.add_theme_constant_override("separation", 10)
	_panel.add_child(menu_column)
	if page == "title":
		wordmark = preload("res://ui_v2/cloud_mark.gd").new()
		menu_column.add_child(wordmark)
	heading = _text(menu_column, title, 34)
	heading.visible = page != "title"
	heading.theme_type_variation = &"JourneyHeading"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary = _text(menu_column, "", 18)
	summary.add_theme_color_override("font_color", Color("d7e6e4"))
	scroll = ScrollContainer.new()
	scroll.name = "MenuScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_column.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if page in ["title", "journey"]:
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	for entry in entries:
		_button(String(entry[0]), entry[1], bool(entry[2]))
	footer = _text(menu_column, "方向键 / 左摇杆选择　 回车 / A 确认　 Esc / B 返回", 16)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_color_override("font_color", Color("bcd1d9"))
	_focus_ring()
	_layout.call_deferred()

func _button(value: String, action: Callable, enabled: bool = true) -> Button:
	var button := Button.new()
	button.text = value
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.y = 44
	button.disabled = not enabled
	button.pressed.connect(action)
	button.focus_entered.connect(func(): scroll.ensure_control_visible.call_deferred(button))
	body.add_child(button)
	if page in ["title","journey"]:
		UI_THEME.style_title_button(button)
	focus_buttons.append(button)
	return button

func _focus_ring() -> void:
	var available: Array[Button] = []
	for button in focus_buttons:
		if not button.disabled:
			available.append(button)
	for index in available.size():
		var button := available[index]
		var before := button.get_path_to(available[(index - 1 + available.size()) % available.size()])
		var after := button.get_path_to(available[(index + 1) % available.size()])
		button.focus_neighbor_top = before
		button.focus_previous = before
		button.focus_neighbor_bottom = after
		button.focus_next = after
		button.focus_neighbor_left = before
		button.focus_neighbor_right = after
	if not available.is_empty():
		var chosen := int(_saved_focus.get(page, 0))
		_focus_button.call_deferred(available[clampi(chosen, 0, available.size() - 1)])

func _focus_button(button: Button) -> void:
	if is_instance_valid(button) and button.is_inside_tree():
		button.grab_focus()
		if scroll.is_ancestor_of(button):
			scroll.ensure_control_visible.call_deferred(button)

func _remember_focus() -> void:
	var owner := get_viewport().gui_get_focus_owner()
	var index := 0
	for button in focus_buttons:
		if not button.disabled:
			if button == owner:
				_saved_focus[page] = index
			index += 1

func _show_title() -> void:
	map.camera.cancel_lantern_framing()
	page = "title"
	page_stack.clear()
	if map.map_open:
		map.set_map_open(false)
	_title_open = true
	_menu_open = false
	if map.controls.settings_open:
		map.controls._close_menu()
	_panel.show()
	var saved := SAVE.read_save(save_path)
	_fill_panel("劈山 · 云开", [["继续旅程", _continue_game, saved.ok], ["新旅程", _confirm_new, true], ["操作设置", _open_settings, true], ["声音设置", _open_audio, true], ["首领试炼 · 夔牛", _open_duel, true], ["山河画卷", _open_gallery, true], ["退出", _quit, true]])
	summary.name = "JourneyGuide"
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	footer.text = "方向键选择    回车确认    " + ("F11 全屏" if _screen_free else "支持手柄")
	var start := "从山脚向右，跟着金色灵萤去东峰。" if _guide_enabled else "从山脚向右，沿东侧石阶去东峰。"
	if saved.ok:
		var fallback := "underworld_portal" if saved.data.active_region == "underworld" else "spawn"
		var checkpoint := String(saved.data.checkpoints.get(saved.data.active_region, fallback))
		var location := String(map.LANDMARK_NAMES.get(checkpoint, "上次的地标"))
		start = "继续旅程 · 从%s出发" % location
		if saved.data.progress.won:
			var opened: Variant = saved.data.world_state.get(map.SPLIT_SCRIPT.STATE_KEY, false)
			start = "母亲已获救 · 继续旅程，重游华山与幽冥" if opened is bool and opened else "母亲已获救 · 重返山顶，挥斧开山"
		var route: Variant = saved.data.world_state.get("lotus_v1")
		if _resumes_cave(route):
			var place: Dictionary = preload("res://maps/lotus/veins.gd").ROOMS.get(route.get("room"),{})
			start = "继续旅程 · 莲灯古道  " + String(place.get("name",""))
	summary.text = start if saved.ok else "从前，娘为我留灯。今晚我去接她。"
	_sync_pause()

func _continue_game() -> void:
	super._continue_game()
	if not _title_open:
		_intro_remaining = 0.0
		var caves: Variant = map.world_state.get("lotus_v1")
		if _resumes_cave(caves):
			_open_lotus("")
		else:
			_enter_game()

func _start_new() -> void:
	super._start_new()
	if not _title_open:
		_intro_remaining = INTRO_DURATION
		_enter_game()

func _enter_game() -> void:
	page = "game"
	page_stack.clear()
	_panel.hide()
	_title_open = false
	_menu_open = false
	map.controls.set_process_input(false)
	_begin_release_guard()
	_sync_pause()
	# Loading a bow save can reveal the pass button before _process sees a change.
	_layout()
	_update_hud()

func _toggle_menu() -> void:
	if _chapter_active() or not journey_initialized or page in ["title", "settings", "map", "audio"]:
		return
	if page == "journey":
		_enter_game()
	else:
		page = "journey"
		_render_journey()
	_sync_pause()

func _render_journey() -> void:
	_menu_open = true
	_panel.show()
	var destination: String = map.current_destination()
	_fill_panel("山  行    ·    旅  程", [])
	var ink := UI_THEME.panel(Color("051624ee"),Color("b7975d88"))
	ink.set_border_width_all(0)
	ink.border_width_right=2
	ink.content_margin_left=32*_ui_scale
	ink.content_margin_right=32*_ui_scale
	ink.content_margin_top=18*_ui_scale
	ink.content_margin_bottom=15*_ui_scale
	_panel.add_theme_stylebox_override("panel",ink)
	heading.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	footer.text="方向键选择    回车确认    Tab 返回    F9 "+SCENERY_NAMES[scenery_mode]
	footer.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	_button("继续探索", _enter_game)
	_button("查看全图与任务", _open_map, not map.trial_active)
	_button("行囊 · 信物与寻莲线索", _open_satchel)
	_button("操作设置", _open_settings)
	_button("声音设置", _open_audio)
	if map.has_bow and not map.trial_active: _button("山隘守关", _open_pass)
	_button("首领试炼 · 夔牛", _open_duel, not map.trial_active)
	if _lotus_anchor() != "": _button(_lotus_label(),_lotus_start)
	if not destination.is_empty() and not map.trial_active:
		_guide_button = _button(_guide_action(), _toggle_guide)
	if map.won and map.central_split.opened and not map.trial_active:
		_button("重温结局 · 山河重逢", _replay_reunion)
	_button("保存并返回标题", _save_and_title)
	_focus_ring()
	var lit: Variant = map.world_state.get("east_lantern_lit", false)
	var lantern: String = "已点亮" if lit is bool and lit else "东峰弓台瞄准风灯，松手射击"
	summary.text = "%s\n信物　%s\n风灯　%s" % [_main_task(destination), _journey_items(), lantern]

func _replay_reunion() -> void:
	_enter_game()
	_ending.present(_save_current(false),map.world_state.get("lotus_v1"))

func _guide_action() -> String:
	return "关闭灵萤引路" if _guide_enabled else "开启灵萤引路"

func _toggle_guide() -> void:
	_guide_enabled = not _guide_enabled
	if not _guide_enabled:
		trail_guide.clear()
	if page == "journey" and is_instance_valid(_guide_button):
		_guide_button.text = _guide_action()
	else:
		_update_hud()

func _guide_pressed(event: InputEvent) -> bool:
	if not _guide_key_free or not event is InputEventKey or not event.pressed or event.echo:
		return false
	if event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed:
		return false
	var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	return code == KEY_G and not map.trial_active and not map.session_paused and not map.map_open \
		and not map.controls.settings_open and not map.current_destination().is_empty()

func _journey_items() -> String:
	var items := PackedStringArray()
	if map.has_bow:
		items.append("后羿弓")
	if map.has_axe:
		items.append("开山斧")
	if map.has_soul:
		items.append("母亲残魂")
	return "、".join(items) if not items.is_empty() else "暂无"

func _open_settings() -> void:
	if _chapter_active():
		return
	_remember_focus()
	page_stack.append(page)
	page = "settings"
	map.controls._open_menu()
	map.controls._layer.hide()
	_render_settings()
	_sync_pause()

func _render_settings() -> void:
	_panel.show()
	_fill_panel("操作设置", [])
	summary.text = "选择动作后按新键；Esc / Start 取消。\n点一下方向，再按住同向跑步。冲刺键短按短冲，长按并给方向疾跑。"
	for action in map.controls.ACTIONS:
		for device in ["keyboard", "gamepad"]:
			var button := _button("", _capture.bind(action, device))
			binding_buttons[action + ":" + device] = button
	status = _text(menu_column, "改键后立即生效并自动保存。", 18)
	menu_column.move_child(status, menu_column.get_child_count() - 2)
	_screen_button = _button(_window_title(), _switch_window)
	_button("恢复默认操作", _reset_bindings)
	_button("完成并返回", _back)
	_refresh_bindings()
	_focus_ring()

func _capture(action: String, device: String) -> void:
	map.controls._begin_capture(action, device)
	status.text = map.controls._status.text

func _reset_bindings() -> void:
	map.controls._restore_defaults()
	status.text = map.controls._status.text

func _refresh_bindings() -> void:
	_guide_key_free = true
	_lotus_key_free = true
	_screen_free = true
	for action in map.controls.ACTIONS:
		for binding in map.controls._keyboard_events[action]:
			if binding is InputEventKey and (binding.physical_keycode == KEY_G or binding.keycode == KEY_G):
				_guide_key_free = false
			if binding is InputEventKey and (binding.physical_keycode == KEY_L or binding.keycode == KEY_L):
				_lotus_key_free = false
			if binding is InputEventKey and (binding.physical_keycode == KEY_F11 or binding.keycode == KEY_F11):
				_screen_free = false
		for device in ["keyboard", "gamepad"]:
			var key: String = action + ":" + device
			if binding_buttons.has(key):
				var events: Array = map.controls._keyboard_events[action] if device == "keyboard" else map.controls._joy_events[action]
				binding_buttons[key].text = "%s · %s：%s" % [map.controls.ACTION_LABELS[action], "键鼠" if device == "keyboard" else "手柄", map.controls._events_name(events)]
	if is_instance_valid(_screen_button): _screen_button.text = _window_title()
	_update_hud()
	_refresh_map_hint()

func _device_changed(_device: String) -> void:
	_update_hud()
	_refresh_map_hint()

func _refresh_map_hint() -> void:
	if page != "map":
		return
	var binding: String = map.controls.prompt("map")
	map.overview_panel.get_node("OverviewCloseHint").text = ("%s / B 返回 · Start 操作设置" if map.controls.active_device == "gamepad" else "%s 返回 · Esc 操作设置") % binding

func _open_map() -> void:
	if map.trial_active:
		return
	_remember_focus()
	page_stack.append(page)
	page = "map"
	_panel.hide()
	map.set_map_open(true)
	_map_focus()
	_sync_pause()

func _map_focus() -> void:
	_refresh_map_hint()
	focus_buttons.clear()
	for button in map_toolbar.get_children():
		focus_buttons.append(button)
	_focus_ring()

func _back(skip_audio_save := false) -> void:
	if page == "settings" and map.controls._capturing_action != "":
		map.controls._cancel_capture()
		status.text = map.controls._status.text
		return
	if page in ["settings", "map", "audio"]:
		if page == "settings":
			map.controls._close_menu()
		elif page == "map":
			map.set_map_open(false)
		elif is_instance_valid(audio_panel) and not skip_audio_save:
			var result: Error = audio_panel.audio.save_settings()
			audio_panel.status.text = "声音设置已保存。" if result == OK else "保存失败（%d），当前设置仍已生效。" % result
			if result != OK:
				summary.text = "保存失败（%d）。可重试保存，或只在本次游戏中使用当前音量。" % result
				if not is_instance_valid(_audio_once):
					_audio_once = _button("仅本次生效并返回", _back.bind(true))
					audio_focus.append(_audio_once)
				_audio_once.grab_focus()
				return
		page = page_stack.pop_back() if not page_stack.is_empty() else "game"
		if page == "journey":
			_render_journey()
		elif page == "map":
			_panel.hide()
			_map_focus()
		elif page == "title":
			_show_title()
		else:
			_enter_game()
	elif page == "journey":
		_enter_game()
	_sync_pause()

func _sync_pause() -> void:
	if not is_instance_valid(shade):
		return
	var dialog_open := _dialog.visible or _save_error.visible or _ending.visible or (is_instance_valid(_audio_popup) and _audio_popup.visible)
	_set_paused(_chapter_active() or page != "game" or _release_guard or dialog_open)
	if map.session_paused:
		trail_guide.clear()
	map.controls.set_process_input(false)
	landscape.visible = page == "title"
	shade.color.a = 0.24 if page == "journey" else 0.72
	shade.visible = page not in ["game", "map", "title", "duel", "lotus", "gallery"]
	map.overview_panel.visible = map.map_open and page == "map"
	map_toolbar.visible = page == "map"
	if map_toolbar.visible:
		_layout.call_deferred()
	_journey_button.visible = page == "game"
	if is_instance_valid(pass_button):
		pass_button.visible = page == "game" and map.has_bow and not map.trial_active
		pass_button.disabled = not map.has_bow or map.trial_active or _release_guard
		pass_button.tooltip_text = "取得弓后可挑战山隘守关" if not map.has_bow else "可选挑战，不替代主线试炼"
	if is_instance_valid(audio_button):
		audio_button.visible = page == "game"
	hud.visible = page == "game"
	if page == "game":
		var owner := get_viewport().gui_get_focus_owner()
		if owner != null:
			owner.release_focus()

func _dialog_changed() -> void:
	_begin_release_guard()
	_sync_pause()
	if not _dialog.visible and not _save_error.visible:
		_focus_ring()

func _on_ending_visibility_changed() -> void:
	_begin_release_guard()
	_sync_pause()
	_update_hud()

func _begin_release_guard() -> void:
	_release_guard = _held_gameplay_input()
	map.player.suppress_gameplay_actions_once()
	map.controls._suppress_world_input_frame = true

func _held_gameplay_input() -> bool:
	for action in map.controls.ACTIONS + [map.controls.SWORD_POINTER_ACTION]:
		if Input.is_action_pressed(action):
			return true
		# Controls._close_menu releases actions. Physical state still owns the guard.
		for binding in InputMap.action_get_events(action):
			if binding is InputEventKey:
				if binding.physical_keycode != 0 and Input.is_physical_key_pressed(binding.physical_keycode):
					return true
				if binding.keycode != 0 and Input.is_key_pressed(binding.keycode):
					return true
			elif binding is InputEventMouseButton and Input.is_mouse_button_pressed(binding.button_index):
				return true
			elif binding is InputEventJoypadMotion:
				for device in [0] + Array(Input.get_connected_joypads()):
					var amount: float = Input.get_joy_axis(device, binding.axis) * binding.axis_value
					if amount > InputMap.action_get_deadzone(action):
						return true
			elif binding is InputEventJoypadButton:
				for device in [0] + Array(Input.get_connected_joypads()):
					if Input.is_joy_button_pressed(device, binding.button_index):
						return true
	return false

func _process(delta: float) -> void:
	if _chapter_active():
		if not _chapter_was_active:
			trail_guide.clear()
		_chapter_was_active = true
		# The chapter reuses these controls and owns its native settings overlay.
		map.controls.set_process_input(true)
		return
	if _chapter_was_active:
		_chapter_was_active = false
		map.controls.set_process_input(false)
		_begin_release_guard()
		_sync_pause()
	if page in ["duel","lotus","gallery","satchel"]: return
	if _panel.visible:
		_fit_panel()
	# Polling gameplay must remain frozen until the menu's held bindings are released.
	if _release_guard and not _held_gameplay_input():
		_release_guard = false
		_sync_pause()
	if _pending_pass and not _release_guard:
		_pending_pass = false
		_launch_pass()
		return
	if page == "settings":
		map.controls._layer.hide()
		status.text = map.controls._status.text if map.controls._status.text != "" else status.text
	# Release may occur during input. Queue here to share the map's deferred read.
	if _hud_waiting_for_release != _release_guard:
		_queue_hud()
	var playing: bool = page == "game" and not map.session_paused
	var guiding: bool = playing and _guide_enabled and not map.trial_active and not map.map_open and not map.controls.settings_open
	trail_guide.follow(map, map.current_destination() if guiding else "", delta)
	if playing:
		_intro_remaining = maxf(0, _intro_remaining - delta)
		_hud_elapsed += delta
		if _hud_elapsed >= 0.1:
			_hud_elapsed = 0.0
			_queue_hud()
	if map.trial_active:
		map._active_encounter._hud.hide()
	if is_instance_valid(pass_button):
		pass_button.disabled = not map.has_bow or map.trial_active or _release_guard
		if pass_button.visible != (page == "game" and map.has_bow and not map.trial_active):
			pass_button.visible = page == "game" and map.has_bow and not map.trial_active
			_layout()
	map.get_node("PaintedMapHUD").hide()

# Merge the timer and interaction changes after the map and its children update.
func _queue_hud() -> void:
	if _hud_queued or page != "game":
		return
	_hud_queued = true
	_update_hud.call_deferred()

func _update_hud() -> void:
	_hud_queued = false
	if not is_instance_valid(hud_task) or page != "game":
		return
	var controls: Node = map.controls
	var task := ""
	var help := ""
	var hint := ""
	var guide := ""
	var life := ""
	if map.trial_active:
		var encounter: Node2D = map._active_encounter
		var sword_round: bool = encounter == map.sword_trial
		task = "切磋 · 守山阵眼（剑）" if sword_round else "试炼 · 镇山阵眼"
		life = "生命 %d / 3 · 复生%s" % [encounter.health, "已用尽" if encounter.revived else "剩余 1 次"]
		hint = encounter._status.text
		if encounter.trial_won:
			help = encounter._hint.text
		else:
			var attack: String = "近身面向阵眼，连按 %s 挥剑" % controls.prompt("sword") if sword_round else "按住 %s 蓄力，松开射箭" % controls.prompt("shoot")
			help = "%s · %s 跳 · 左灯前 %s 返回" % [attack, controls.prompt("jump"), controls.prompt("interact")]
	else:
		var destination: String = map.current_destination()
		task = _main_task(destination).replace("主线 · ", "◆  ")
		hint = _action_hint(destination)
		help = "%s 查看路线" % controls.prompt("map")
		if not _lotus_anchor().is_empty():
			help += "   ·   " + ("L 进入莲灯古道" if _lotus_key_free and controls.active_device == "keyboard" else "从旅程进入莲灯古道")
		if not destination.is_empty():
			guide = ("G " if _guide_key_free and controls.active_device == "keyboard" else "旅程中") + _guide_action()
			guide = guide.replace("灵萤引路", "引路")
	_hud_waiting_for_release = _release_guard
	if _release_guard:
		hint = "松开按键和摇杆后继续" if controls.active_device == "gamepad" else "松开按键后继续"
		help = ""
		guide = ""
	var changed := _set_hud_line(hud_task, task)
	changed = _set_hud_line(trial_life, life) or changed
	changed = _set_hud_line(hud_hint, hint) or changed
	changed = _set_hud_line(hud_help, help) or changed
	changed = _set_hud_line(hud_guide, guide) or changed
	var journey_text := "旅程 · Start" if controls.active_device == "gamepad" else "旅程 · Tab"
	if _journey_button.text != journey_text:
		_journey_button.text = journey_text
		_layout()
	if changed:
		_fit_hud.call_deferred()

func _main_task(destination: String) -> String:
	if destination != "bow":
		_bow_support = ""
	match destination:
		"bow":
			var support: StaticBody2D = map.standing_body()
			if support != null:
				_bow_support = String(support.get_meta("platform_id", ""))
			if _bow_support in ["repair_flight_004", "repair_landing_004"]:
				return "主线 · 东峰取弓　走右下古道，或跳右上石台"
			if _bow_support in ["repair_flight_016", "repair_landing_016", "repair_flight_017"]:
				return "主线 · 东峰取弓　沿古道向右走"
			if _bow_support == "repair_ridge_step_04":
				return "主线 · 东峰取弓　向右二段跳，接回古道"
			if _bow_support.begins_with("repair_ridge_step_"):
				return "主线 · 东峰取弓　向右跳过日纹踏石"
			return "主线 · 东峰取弓　沿石阶折返向上"
		"forge":
			var chapter: Variant = map.world_state.get("chapter_v2_west_forge")
			if chapter is Dictionary:
				match chapter.get("stage"):
					"axe_forged": return "主线 · 返回工坊试劈斧纹岩"
					"braced", "core_taken", "forging": return "主线 · 返回西峰工坊完成铸斧"
					"rescued", "guided", "surveyed": return "主线 · 返回西峰，守住石门取铁芯"
			return "主线 · 去西峰炉庭，救工人、铸开山斧"
		"summit":
			var axe: String = map.controls.prompt("axe_attack")
			if axe == "未设置":
				return "主线 · 在操作设置中绑定「斧重击」，登顶劈山"
			if map.nearby_landmark() == "summit":
				return "主线 · 劈开中央山体" if map.won else "主线 · 劈山救母"
			return ("主线 · 重返山顶，按 %s 劈开山体" if map.won else "主线 · 沿中央古道登顶，按 %s 挥斧救母") % axe
		"":
			return "母亲已获救 · 继续探索华山与幽冥"
	return "主线 · " + map._objective_text()

func _action_hint(destination: String) -> String:
	var controls: Node = map.controls
	var key: String = map.nearby_landmark()
	if map.central_split.contains_player():
		return map.hint.text
	if key == "summit":
		return map._summit_hint()
	if "portal" in key:
		if map.portal_cooldown > 0.0:
			return "%s · 传送门正在恢复" % map.LANDMARK_NAMES[key]
		if key != destination:
			return map.hint.text
	if key == destination:
		match key:
			"bow":
				return "%s 取后羿弓" % controls.prompt("interact")
			"forge":
				return "%s 进入西峰工坊" % controls.prompt("interact")
			"soul":
				return "%s 寻回母亲残魂" % controls.prompt("interact")
			"upper_portal":
				return "%s 进入幽冥" % controls.prompt("interact")
			"underworld_portal":
				return "%s 返回华山" % controls.prompt("interact")
	var local: String = map.hint.text
	var notice: String = map.message.text if map.message.visible and map._message_remaining > 0.0 else ""
	# The map sets the entrance hint using the same radius as interaction.
	if local.contains("剑术切磋") and not notice.begins_with("剑术切磋未通过"):
		return "%s 剑术切磋（可选）" % controls.prompt("interact")
	if local.contains("镇山阵眼试炼") and not notice.begins_with("试炼未通过"):
		if not map.has_bow:
			return "镇山阵眼 · 先到东峰取弓再来挑战"
		if map.world_state.get("shortcut_open", false):
			return "%s 进入镇山阵眼 · 右门通往中央古道" % controls.prompt("interact")
		return "%s 挑战镇山阵眼 · 胜后开通中央古道捷径" % controls.prompt("interact")
	if not notice.is_empty():
		# These notices arrive as text with the binding used at the time of the event.
		if notice.begins_with("可选 · 站在弓台瞄准风灯"):
			return "可选 · 瞄准右侧风灯，按住 %s 一秒后松开" % controls.prompt("shoot") if key == "bow" else ""
		if notice.begins_with("风灯点亮了"):
			return "风灯已亮 · 向左到路牌，%s＋%s 下穿" % [controls.prompt("move_down"), controls.prompt("jump")]
		if notice.begins_with("取得后羿弓；"):
			return "后羿弓 · 瞄准后按住 %s，松手射箭" % controls.prompt("shoot")
		return notice
	if map.hint.text.begins_with("旧路向左") or map.hint.text.begins_with("桥下旧路"):
		return map.hint.text
	if trail_guide.visible and key.is_empty() and map.player.is_on_floor():
		if destination == "bow" and _bow_support.begins_with("repair_ridge_step_"):
			return ""
		var offset: Vector2 = trail_guide.to_trail
		if trail_guide.drop_ahead and offset.y > 36.0:
			return "%s＋%s 下穿，落到金萤所在的石道" % [controls.prompt("move_down"), controls.prompt("jump")]
		if absf(offset.x) > 300.0 or absf(offset.y) > 166.0:
			var side := "左" if offset.x < -110.0 else ("右" if offset.x > 110.0 else "")
			var height := "上" if offset.y < -100.0 else ("下" if offset.y > 100.0 else "")
			return "回到%s%s方有金萤的石道" % [side, height]
	if local.contains("向下劈山"):
		return ""
	if destination == "bow" and _intro_remaining > 0:
		var from_start: Vector2 = map.player.global_position - map.landmark_position("spawn")
		if key == "spawn" or (from_start.x > 0 and from_start.x < 780.0 and from_start.y <= 0):
			return "%s 向右走 · %s 双跳 · %s 互动" % [controls.prompt("move_right"), controls.prompt("jump"), controls.prompt("interact")]
	# Ambient lessons and non-actionable landmarks need no persistent HUD row.
	if local.begins_with("石道可从") or local.begins_with("贴住岩壁") or local.begins_with("中央山体尚未") or local.begins_with("此处物品已取得") or key == "mother_mid":
		return ""
	return local

func _set_hud_line(label: Label, text: String) -> bool:
	if label.text == text and label.visible == not text.is_empty():
		return false
	label.text = text
	label.visible = not text.is_empty()
	return true

func _fit_hud() -> void:
	var width: float = _journey_button.position.x - hud.position.x - 8
	hud.size = Vector2(clampf(width, 1.0, (504.0 if map.trial_active else 430.0) * _ui_scale), 0)

func _layout() -> void:
	if not is_instance_valid(ui_root):
		return
	var area := get_viewport_rect().size
	var fit := minf(area.x / 1280.0, area.y / 720.0)
	_ui_scale = clampf(fit, 0.78 if area.y < 480 else 0.92, 1.5)
	ui_root.theme.default_font_size = roundi(20 * _ui_scale)
	ui_root.theme.set_font_size("font_size", "Button", roundi(21 * _ui_scale))
	if is_instance_valid(heading):
		var spacing := 5 if area.y < 580 else roundi((6 if page in ["title", "journey"] else 9) * _ui_scale)
		if page == "title" and is_instance_valid(wordmark):
			wordmark.custom_minimum_size.y = minf(152 * _ui_scale, area.y * 0.216)
		menu_column.add_theme_constant_override("separation", spacing)
		body.add_theme_constant_override("separation", spacing)
		heading.add_theme_font_size_override("font_size", roundi((50 if page == "title" else 34) * _ui_scale))
		summary.add_theme_font_size_override("font_size", roundi(19 * _ui_scale))
		footer.add_theme_font_size_override("font_size", roundi(16 * _ui_scale))
		if page == "settings" and is_instance_valid(status):
			status.add_theme_font_size_override("font_size", roundi(18 * _ui_scale))
		for button in focus_buttons:
			if body.is_ancestor_of(button):
				button.custom_minimum_size.y = roundf((38 if area.y < 580 or page=="journey" else 46) * _ui_scale)
				if page == "title":
					button.add_theme_font_size_override("font_size", roundi(25 * _ui_scale))
	_fit_panel()
	var inset := roundf(16 * _ui_scale)
	var stacked := area.x < 880.0
	var buttons: Array[Button] = [_journey_button, pass_button, audio_button]
	if not stacked:
		buttons.reverse()
	var edge := Vector2(area.x - inset, inset)
	for button in buttons:
		if not is_instance_valid(button) or (button == pass_button and (not map.has_bow or map.trial_active)):
			continue
		var width := 126 if stacked or button == _journey_button else (116 if button == pass_button else 78)
		button.add_theme_font_size_override("font_size", roundi(18 * _ui_scale))
		button.custom_minimum_size = Vector2(width, 38) * _ui_scale
		var glass := UI_THEME.panel(Color("071927c9"),Color("b5e1e655"))
		glass.set_corner_radius_all(18)
		button.add_theme_stylebox_override("normal",glass)
		button.size = button.get_combined_minimum_size().ceil()
		button.position = edge - Vector2(button.size.x, 0)
		if stacked:
			edge.y += button.size.y + 6
		else:
			edge.x -= button.size.x + 8
	hud_task.add_theme_font_size_override("font_size", roundi(21 * _ui_scale))
	for label: Label in [trial_life, hud_hint]:
		label.add_theme_font_size_override("font_size", roundi(18 * _ui_scale))
	for label: Label in [hud_help, hud_guide]:
		label.add_theme_font_size_override("font_size", roundi(16 * _ui_scale))
	hud.position = Vector2(inset, inset)
	_fit_hud()
	_fit_hud.call_deferred()
	map_host.scale = Vector2.ONE * fit
	map_host.position = (area - Vector2(1280, 720) * fit) * 0.5
	map_toolbar.scale = Vector2.ONE * minf(1.0, fit)
	map_toolbar.size = map_toolbar.get_combined_minimum_size()
	map_toolbar.position = Vector2(area.x - map_toolbar.size.x * map_toolbar.scale.x - inset, inset)

func _fit_panel() -> void:
	# Wrapped labels update minimum height after container sorting, including on resize.
	var area := get_viewport_rect().size
	var width := minf(680 * _ui_scale, area.x - 32)
	var height := minf(632 * _ui_scale, area.y - 32)
	if page == "title":
		width = minf(area.x - 32, clampf(area.x * 0.35, 368 * _ui_scale, 478 * _ui_scale))
		height = minf(647 * _ui_scale, area.y - 34)
		_panel.position = Vector2(minf(area.x * 0.079, (area.x - width) * 0.5), (area.y - height) * 0.5).round()
	else:
		if page=="journey":
			width=minf(area.x-8.0, 490.0*_ui_scale)
			height=area.y
			_panel.position=Vector2.ZERO
		else:
			_panel.position = ((area - Vector2(width, height)) * 0.5).round()
	_panel.size = Vector2(width, height)

func _input(event: InputEvent) -> void:
	if page=="game" and not _chapter_active() and not map.trial_active and not map.session_paused and not map.controls.settings_open and not map.map_open and _scenery_shortcut(event): return
	if page in ["lotus", "gallery", "satchel"] or _chapter_active():
		return
	var pressed := event.is_pressed() and not event.is_echo()
	if event is InputEventKey and pressed:
		map.controls._set_device("keyboard")
	elif event is InputEventMouseButton and pressed:
		map.controls._set_device("keyboard")
	elif (event is InputEventJoypadButton and pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.4):
		map.controls._set_device("gamepad")
	if page == "duel":
		_duel.handle(event)
		get_viewport().set_input_as_handled()
		return
	if _dialog.visible or _save_error.visible or _ending.visible or (is_instance_valid(_audio_popup) and _audio_popup.visible):
		return # Godot's modal Window owns the event and focus.
	if page == "settings" and map.controls._capturing_action != "":
		if pressed and event is InputEventKey and (event.keycode == KEY_TAB or event.physical_keycode == KEY_TAB):
			map.controls._status.text = "Tab 保留为旅程菜单入口，请换一个按键。"
			get_viewport().set_input_as_handled()
			return
		map.controls._input(event)
		status.text = map.controls._status.text
		get_viewport().set_input_as_handled()
		return
	if pressed and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		for control in [_journey_button,pass_button,audio_button,map_toolbar]:
			if is_instance_valid(control) and control.is_visible_in_tree() and control.get_global_rect().has_point(event.position):
				return
	var escape: bool = pressed and event is InputEventKey and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)
	var tab: bool = pressed and event is InputEventKey and (event.keycode == KEY_TAB or event.physical_keycode == KEY_TAB)
	var start: bool = pressed and event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START
	var cancel: bool = pressed and event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B
	if page == "game":
		if _release_guard:
			# A new press can arrive after release but before the next process tick.
			if not _pending_pass and not event.is_pressed() and not _held_gameplay_input():
				_release_guard = false
				_sync_pause()
			get_viewport().set_input_as_handled()
			return
		if tab or start:
			_toggle_menu()
		elif escape:
			_open_settings()
		elif event.is_action_pressed("map") and not event.is_echo() and not map.trial_active:
			_open_map()
		elif _lotus_key_free and pressed and event is InputEventKey and (event.keycode == KEY_L or event.physical_keycode == KEY_L) and not event.alt_pressed and not event.ctrl_pressed and not event.meta_pressed and not event.shift_pressed and not _lotus_anchor().is_empty():
			_lotus_start()
		elif _guide_pressed(event):
			_toggle_guide()
		else:
			map._input(event) # Preserve the map's existing development/debug shortcuts.
			return
	elif page == "map" and (escape or start):
		_open_settings()
	elif page == "map" and event.is_action_pressed("map") and not event.is_echo():
		_back()
	elif escape or cancel or (start and page == "settings") or (tab and page == "journey"):
		_back()
	elif page == "audio" and _navigate_audio(event):
		pass
	elif page != "audio" and _navigate(event):
		pass
	elif event is InputEventMouse or event is InputEventScreenTouch:
		return # GUI controls process mouse events; the world remains paused.
	get_viewport().set_input_as_handled()

func _navigate(event: InputEvent) -> bool:
	var step := 0
	if event is InputEventJoypadMotion:
		if event.axis != JOY_AXIS_LEFT_Y:
			return true
		if absf(event.axis_value) < 0.3:
			_axis_latched = false
		elif not _axis_latched and absf(event.axis_value) > 0.6:
			step = 1 if event.axis_value > 0 else -1
			_axis_latched = true
	elif event.is_pressed() and not event.is_echo():
		if event.is_action_pressed("ui_down") or event.is_action_pressed("ui_right") or (event is InputEventKey and event.keycode == KEY_TAB):
			step = -1 if event is InputEventKey and event.shift_pressed else 1
		elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_left"):
			step = -1
		elif event.is_action_pressed("ui_accept") or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A):
			var focused := get_viewport().gui_get_focus_owner() as Button
			if focused in focus_buttons and not focused.disabled:
				focused.pressed.emit()
			return true
	if step != 0:
		var available: Array[Button] = []
		for button in focus_buttons:
			if not button.disabled:
				available.append(button)
		if not available.is_empty():
			var index := available.find(get_viewport().gui_get_focus_owner())
			available[posmod(index + step, available.size())].grab_focus()
		return true
	return false

