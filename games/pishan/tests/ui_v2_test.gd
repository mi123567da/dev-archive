extends SceneTree
## Run with -- --size=960x540 [--capture]. Uses isolated absolute save/settings paths.
const SCENE := preload("res://ui_v2/pishan_ui.tscn")
const SUMMIT_INPUT := preload("integrated_campaign_test.gd").SummitInput
const SAVE := preload("res://maps/painted_save.gd")
var session: Node2D
var checks := 0
var failures := 0
var resolution := Vector2i(1280, 720)
var capture := false
var out_dir := ""
var prefix := ""

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--size="):
			var values := argument.trim_prefix("--size=").split("x")
			resolution = Vector2i(int(values[0]), int(values[1]))
		capture = capture or argument == "--capture"
	call_deferred("_run")

func _run() -> void:
	out_dir = ProjectSettings.globalize_path("res://../evidence/" if capture else "user://") + "/"
	prefix = "%dx%d" % [resolution.x, resolution.y]
	root.content_scale_size = Vector2i.ZERO
	root.size = resolution
	var save_path := out_dir + prefix + "-save.json"
	# Retain existing artifacts: each test uses a unique file and never touches user saves.
	save_path = out_dir + prefix + "-%d-save.json" % Time.get_ticks_usec()
	session = SCENE.instantiate()
	session.save_path = save_path
	root.add_child(session)
	session.map.controls.settings_path = out_dir + prefix + "-controls.cfg"
	session.map.controls._restore_defaults()
	await _frames(5)
	_check(session.page == "title" and session.map.player.controls_frozen, "标题暂停游戏")
	_check(session.focus_buttons[0].disabled, "无存档时继续旅程禁用")
	_check(root.gui_get_focus_owner().text == "新旅程", "焦点跳过禁用的继续旅程")
	await _snapshot("01-标题")
	await _key(KEY_UP)
	_check(root.gui_get_focus_owner().text == "退出", "键盘向上循环焦点")
	await _joy(JOY_BUTTON_DPAD_DOWN)
	_check(root.gui_get_focus_owner().text == "新旅程", "模拟手柄方向键循环焦点")
	await _axis(0.9)
	_check(root.gui_get_focus_owner().text == "操作设置", "模拟左摇杆移动焦点")
	await _axis(0.9)
	_check(root.gui_get_focus_owner().text == "操作设置", "摇杆保持不重复跳焦点")
	await _axis(0.0)
	await _joy(JOY_BUTTON_A)
	_check(session.page == "settings", "模拟手柄A进入设置")
	await _joy(JOY_BUTTON_B)
	_check(session.page == "title" and session.map.session_paused, "设置返回标题仍暂停")
	# Navigate and confirm with the actual viewport event pipeline.
	session.focus_buttons[1].grab_focus()
	await _key(KEY_ENTER)
	await _frames(8)
	_check(session.page == "game" and session.journey_initialized, "回车新建旅程")
	_check(SAVE.read_save(save_path).ok, "新旅程使用隔离存档")
	session.map.has_bow = true
	session.map.player.can_shoot = true
	await _frames(8)
	session._update_hud()
	_check(session.hud_task.text.contains("西") and session.hud_task.text.contains("炉庭"), "取得弓后主线指向西侧炉庭")
	await _snapshot("02-探索")
	await _key(KEY_TAB)
	_check(session.page == "journey" and session.map.session_paused, "Tab打开旅程并暂停")
	var expected_summary := "主线 · 去西峰炉庭，救工人、铸开山斧\n信物　后羿弓\n风灯　东峰弓台瞄准风灯，松手射击"
	_check(session.summary.is_visible_in_tree() and session.summary.text == expected_summary, "旅程显示物品与可选支线")
	await _snapshot("03-旅程")
	var location: Vector2 = session.map.player.global_position
	var shots: int = session.map.player.shots_fired
	Input.action_press("move_right")
	Input.action_press("jump")
	Input.action_press("interact")
	Input.action_press("shoot")
	await _frames(12)
	_check(session.map.player.global_position.distance_to(location) < 0.01, "旅程中移动和跳跃不进入游戏")
	_check(session.map.player.shots_fired == shots, "旅程中射箭不进入游戏")
	session._enter_game()
	await _frames(14)
	_check(session.map.player.controls_frozen and session.map.player.shots_fired == shots, "关闭后按住操作键仍隔离")
	for action in ["move_right", "jump", "interact", "shoot"]: Input.action_release(action)
	await _frames(5)
	_check(not session.map.player.controls_frozen, "松开操作键才恢复探索")
	await _key(KEY_TAB)
	session._open_settings()
	await _frames(4)
	_check(session.page == "settings" and session.map.session_paused, "旅程叠加设置仍暂停")
	await _snapshot("04-设置")
	# Every settings entry must be reachable and scroll with keyboard focus.
	for button in session.focus_buttons:
		button.grab_focus()
		await _frames(2)
		var clipped: Rect2 = session.scroll.get_global_rect().intersection(button.get_global_rect())
		_check(clipped.size.y >= button.size.y - 1, "设置焦点可见：" + button.text)
	session._capture("jump", "keyboard")
	await _key(KEY_J)
	_check(session.map.controls._capturing_action == "jump" and session.status.text.contains("已分配"), "改键冲突提示且继续等待")
	await _key(KEY_TAB)
	_check(session.map.controls._capturing_action == "jump" and session.status.text.contains("保留"), "Tab保留为菜单入口")
	await _key(KEY_H)
	_check(session.map.controls.prompt("jump") == "H", "改键后的键盘提示更新")
	session._capture("shoot", "keyboard")
	await _mouse(MOUSE_BUTTON_RIGHT)
	_check(session.map.controls.prompt("shoot").contains("鼠标右键"), "鼠标改键及中文提示")
	session._capture("jump", "gamepad")
	await _joy(JOY_BUTTON_RIGHT_SHOULDER)
	_check(session.map.controls.prompt("jump") == "RB", "模拟手柄改键及提示")
	session._capture("interact", "gamepad")
	await _joy(JOY_BUTTON_START)
	_check(session.page == "settings" and session.map.controls._capturing_action == "", "Start只取消捕获且保留设置页")
	await _joy(JOY_BUTTON_B)
	_check(session.page == "journey" and session.map.player.controls_frozen, "B关闭设置回原旅程且不释放暂停")
	await _joy(JOY_BUTTON_B)
	_check(session.page == "game", "B关闭旅程")
	await _key(KEY_M)
	_check(session.page == "map" and session.map.map_open and session.map.player.controls_frozen, "全图入口及暂停")
	await _snapshot("05-全图")
	await _key(KEY_ESCAPE)
	_check(session.page == "settings", "全图上打开设置")
	session._capture("map", "keyboard")
	await _key(KEY_G)
	_check(session.map.controls.prompt("map") == "G", "全图改键即时提示")
	await _key(KEY_ESCAPE)
	_check(session.page == "map" and session.map.player.controls_frozen, "关闭设置回全图仍暂停")
	await _key(KEY_G)
	await _frames(4)
	_check(session.page == "game" and not session.map.map_open, "改键后的G关闭全图")
	await _key(KEY_M)
	_check(session.page == "game", "旧全图键不再触发")
	await _key(KEY_G)
	_check(session.page == "map", "改键后的G打开全图")
	var close_hint: Label = session.map.overview_panel.get_node("OverviewCloseHint")
	_check(close_hint.text.contains("G"), "全图显示改后的 G 返回键：" + close_hint.text)
	await _joy(JOY_BUTTON_DPAD_RIGHT)
	_check(close_hint.text.contains("Back") and close_hint.text.contains("Start"), "全图切手柄后显示返回和设置键：" + close_hint.text)
	_check(root.gui_get_focus_owner() == session.map_toolbar.get_child(1), "全图方向键选中操作设置")
	await _click(session.map_toolbar.get_child(1))
	_check(session.page == "settings", "全图鼠标点击操作设置")
	if session.page == "settings": await _key(KEY_ESCAPE)
	await _joy(JOY_BUTTON_B)
	await _frames(4)
	session._update_hud()
	_check(session.hud_help.text.begins_with("Back 查看路线") and session.hud_help.text.contains("从旅程进入莲灯古道") and not session.hud_hint.visible, "探索 HUD 切换到手柄路线键并隐藏无关操作")
	await _key(KEY_G)
	# Close the map, release G and press Tab before the next process tick.
	for item in [[KEY_G, true], [KEY_G, false], [KEY_TAB, true], [KEY_TAB, false]]:
		var edge := InputEventKey.new()
		edge.keycode = item[0]
		edge.physical_keycode = item[0]
		edge.pressed = item[1]
		Input.parse_input_event(edge)
		Input.flush_buffered_events()
	await _frames(3)
	_check(session.page == "journey", "G 关闭地图后同帧松键再按 Tab 打开暂停：" + session.page)
	if session.page == "journey": await _key(KEY_TAB)
	var config := ConfigFile.new()
	_check(config.load(session.map.controls.settings_path) == OK and config.get_value("keyboard", "map")[0].physical == KEY_G, "新绑定写入隔离配置")
	# Mouse activation is injected at engine-computed button centers.
	await _click(session._journey_button)
	_check(session.page == "journey", "鼠标点击旅程按钮")
	session._save_and_title()
	await _frames(4)
	_check(session.page == "title" and not session.focus_buttons[0].disabled, "保存返回标题可继续")
	session._confirm_new()
	await _frames(3)
	_check(session._dialog.visible and session.map.player.controls_frozen, "新旅程覆盖先确认且暂停")
	session._dialog.canceled.emit()
	session._dialog.hide()
	await _frames(4)
	_check(SAVE.read_save(save_path).data.progress.has_bow, "取消覆盖保留进度")
	session._continue_game()
	await _frames(8)
	_check(session.page == "game" and session.map.has_bow, "继续旅程恢复物品")
	session.map.enter_trial()
	await _frames(4)
	session._update_hud()
	_check(session.trial_life.text.contains("剩余 1 次"), "试炼生命与首次复生提示")
	await _snapshot("06-试炼")
	await _joy(JOY_BUTTON_START)
	_check(session.page == "journey" and session.map.trial.paused, "模拟Start暂停试炼")
	var attack_phase: float = session.map.trial.attack_phase
	session._open_settings()
	await _frames(15)
	_check(is_equal_approx(session.map.trial.attack_phase, attack_phase), "叠加设置冻结试炼时间")
	session._back()
	_check(session.map.trial.paused, "关闭试炼设置保留旅程暂停")
	session.map.trial.revived = true
	session.map.trial.health = 2
	session._enter_game()
	await _frames(4)
	session._update_hud()
	_check(session.trial_life.text.contains("生命 2 / 3") and session.trial_life.text.contains("已用尽"), "恢复游戏时显示生命和复生耗尽状态（UI状态夹具）")
	session.map.trial.exit()
	session.save_path = out_dir + "missing-parent/save.json"
	session._save_and_title()
	await _frames(3)
	_check(session._save_error.visible and session.page == "game" and session.map.player.controls_frozen, "保存失败不离开游戏且弹窗暂停")
	session._save_error.hide()
	await _frames(4)
	_check(not session.map.player.controls_frozen, "保存错误弹窗关闭恢复")
	session.save_path = save_path
	var summit: Dictionary = SAVE.read_save(save_path).data
	summit.checkpoints.mountain = "summit"
	summit.progress.has_bow = true
	summit.progress.has_axe = true
	summit.progress.has_soul = true
	session.map.apply_campaign(summit)
	await SUMMIT_INPUT.play(session.map, _frames, _check, session._ending)
	_check(session.map.won and session._ending.visible and session.map.player.controls_frozen, "救母结果弹窗暂停且保留存档")
	session._ending.hide()
	await _frames(4)
	_check(not session.map.player.controls_frozen, "结果弹窗关闭恢复探索")
	session.queue_free()
	await process_frame
	print("UI_V2_RESULT size=%s renderer=%s checks=%d failures=%d" % [resolution, DisplayServer.get_name(), checks, failures])
	quit(1 if failures else 0)

func _snapshot(name: String) -> void:
	await _frames(4)
	var viewport_rect := Rect2(Vector2.ZERO, Vector2(resolution))
	_check(session.get_viewport_rect().size == Vector2(resolution), name + "实际视口尺寸")
	if session._panel.visible:
		_check(viewport_rect.encloses(session._panel.get_global_rect()), name + "面板位于屏幕内")
		_check(session.scroll.size.x > 0 and session.scroll.size.x < session._panel.size.x, name + "面板内容有有效边距")
		_check(viewport_rect.encloses(session.footer.get_global_rect()), name + "固定返回提示可见")
		if session.page == "settings":
			_check(viewport_rect.encloses(session.status.get_global_rect()), "改键状态固定可见")
	if session.hud.visible:
		print("HUD_RECT ", session.hud.get_global_rect(), " viewport=", viewport_rect)
		_check(viewport_rect.encloses(session.hud.get_global_rect()), name + "提示位于屏幕内")
	if session.page == "map":
		var map_rect := Rect2(session.map_host.position, Vector2(1280,720) * session.map_host.scale)
		_check(viewport_rect.encloses(map_rect), "全图完整等比适配屏幕")
	if capture and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var error := root.get_texture().get_image().save_png(out_dir + prefix + "-" + name + ".png")
		_check(error == OK, "截图保存：" + name)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(2)

func _joy(code: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(2)

func _axis(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = value
	Input.parse_input_event(event)
	await _frames(2)

func _mouse(code: MouseButton, at: Vector2 = Vector2(5,5)) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = code
		event.position = at
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames(2)

func _click(button: Button) -> void:
	await _mouse(MOUSE_BUTTON_LEFT, button.get_global_rect().get_center())

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1
	print(("PASS " if ok else "FAIL ") + message)
