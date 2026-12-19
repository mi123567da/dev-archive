extends SceneTree
const SAVE := preload("res://maps/painted_save.gd")
var session: Node2D
var checks := 0
var failures := 0
var resolution := Vector2i(1280,720)
var capture := false
var out_dir := ""
var sword_count := 0
var axe_count := 0
func _initialize() -> void:
    root.unfocusable = true
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--size="):
            var parts := arg.trim_prefix("--size=").split("x")
            resolution = Vector2i(int(parts[0]), int(parts[1]))
        capture = capture or arg == "--capture"
    call_deferred("_run")
func _run() -> void:
    root.content_scale_size = Vector2i.ZERO
    root.size = resolution
    out_dir = ProjectSettings.globalize_path("res://../evidence/")
    var main_path: String = ProjectSettings.get_setting("application/run/main_scene")
    session = load(main_path).instantiate()
    session.save_path = "user://ui-integrated-campaign.json"
    root.add_child(session)
    session.map.controls.settings_path = "user://ui-integrated-controls.cfg"
    session.map.controls._restore_defaults()
    await frames(5)
    print("ENTRY=",main_path," SCRIPT=",session.get_script().resource_path," USER_DATA_DIR=",OS.get_user_data_dir())
    check(session.get_script().resource_path == "res://ui_v2/session_ui.gd", "default and compatibility entry load new UI")
    var sound_entry: Button
    for button in session.focus_buttons:
        if button.text == "声音设置": sound_entry = button
    await click(sound_entry)
    check(session.page == "audio" and session.map.session_paused, "title sound entry opens with pause")
    await frames(4)
    var audio: Node = session.get_node("AudioBridge").audio
    var initial: float = audio.settings.master
    await key(KEY_LEFT)
    check(is_equal_approx(audio.settings.master, initial - 0.05), "keyboard adjusts real audio service")
    await key(KEY_TAB)
    check(root.gui_get_focus_owner() == session.audio_panel.sliders.music, "Tab reaches next volume channel")
    await joy(JOY_BUTTON_DPAD_RIGHT)
    check(is_equal_approx(audio.settings.music, 0.70), "simulated gamepad changes volume")
    await snapshot("07-声音")
    await joy(JOY_BUTTON_B)
    check(session.page == "title" and session.map.session_paused, "sound returns to original title pause")
    var settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(audio.settings_path))
    check(is_equal_approx(settings.master, initial - 0.05) and is_equal_approx(settings.music, 0.70), "sound returns with settings persisted")
    session._confirming_new = true
    session._start_new()
    await frames(8)
    check(not session.map.has_bow and not session.pass_button.visible and session.pass_button.disabled
        and session.pass_button.tooltip_text == "取得弓后可挑战山隘守关", "mountain pass hidden and locked before acquiring the bow")
    session.map.player.sword_swung.connect(func(_hits: int): sword_count += 1)
    session.map.player.weapons_v2.attack_started.connect(func(weapon: String):
        if weapon == "axe": axe_count += 1)
    await key(KEY_V)
    check(axe_count == 0, "default V cannot bypass axe ownership")
    session.map.has_bow = true
    session.map.player.can_shoot = true
    await frames(2)
    check(session.pass_button.is_visible_in_tree() and not session.pass_button.disabled
        and session.pass_button.text == "山隘守关", "mountain pass visible and enabled with bow")
    session.map.has_axe = true
    session.map.player.can_axe = true
    session.map.world_state["ui_foreign_marker"] = 47
    session._update_hud()
    await frames(4)
    check(not session.hud_hint.visible and session.hud_help.text.begins_with("M 查看路线") and session.hud_help.text.contains("L 进入莲灯古道"), "campaign HUD keeps route shortcut instead of persistent weapon controls")
    var shots: int = session.map.player.shots_fired
    await key(KEY_J)
    check(session.map.player.shots_fired > shots, "real J shoots in new UI")
    await key(KEY_K)
    check(sword_count == 1, "real K swings sword in new UI")
    await key(KEY_V)
    check(axe_count == 1, "real V starts acquired axe")
    await frames(55)
    await joy(JOY_BUTTON_B)
    check(sword_count == 2 and session.page == "game", "simulated B swings sword without opening menus")
    await joy(JOY_BUTTON_RIGHT_STICK)
    check(axe_count == 2, "simulated right stick click starts axe")
    await frames(55)
    shots = session.map.player.shots_fired
    await joy(JOY_BUTTON_X)
    check(session.map.player.shots_fired > shots, "simulated X shoots")
    session._update_hud()
    check(session.hud_help.text.begins_with("Back 查看路线") and session.hud_help.text.contains("从旅程进入莲灯古道") and not session.hud_hint.visible, "campaign HUD updates to the gamepad route shortcut")
    await snapshot("08-新武器入口")
    await key(KEY_ESCAPE)
    check(session.page == "settings", "gameplay Escape opens new settings")
    for action in ["sword","axe_attack"]:
        check(session.binding_buttons.has(action+":keyboard") and session.binding_buttons.has(action+":gamepad"), "new weapon binding rows present: "+action)
    await key(KEY_J, true)
    var before: int = session.map.player.shots_fired
    session._back()
    await frames(12)
    check(session.map.player.controls_frozen and session.map.player.shots_fired == before, "physical held J stays guarded after settings releases action")
    await key(KEY_J, false)
    await frames(4)
    check(not session.map.player.controls_frozen, "physical J release restores gameplay")
    session.map.enter_sword_trial()
    await frames(5)
    session._update_hud()
    check(session.hud_task.text.contains("剑") and session.hud_help.text.contains("挥剑") and not session.map.sword_trial._hud.visible, "sword encounter HUD reads active encounter")
    await joy(JOY_BUTTON_START)
    check(session.page == "journey" and session.map.sword_trial.paused, "Start pauses sword encounter")
    var phase: float = session.map.sword_trial.attack_phase
    session._open_audio()
    await frames(9)
    check(is_equal_approx(phase, session.map.sword_trial.attack_phase), "audio page preserves sword encounter clock pause")
    session._back()
    check(session.page == "journey" and session.map.sword_trial.paused, "audio back retains journey pause")
    session._enter_game()
    await frames(4)
    session.map.sword_trial.exit()
    await frames(4)
    session.map.has_axe = false
    session.map.player.can_axe = false
    session.map.chapter_bridge.enter()
    await frames(6)
    var chapter: Node2D = session.map.chapter_bridge.chapter
    check(session.map.chapter_bridge.active and session.map.session_paused and not session._layer.visible, "chapter hides new menu layer and owns main map pause")
    session._toggle_menu()
    check(session.page == "game" and not session._menu_open, "journey rejected during chapter")
    chapter._toggle_pause()
    var forge_phase: float = chapter.forge_phase
    await key(KEY_ESCAPE)
    check(session.map.controls.settings_open and session.page == "game" and session.map.controls._layer.visible, "chapter Escape uses native controls settings")
    await frames(8)
    check(chapter.player.controls_frozen and is_equal_approx(chapter.forge_phase, forge_phase), "chapter local pause survives settings overlay")
    await key(KEY_ESCAPE)
    check(chapter.local_paused and chapter.player.controls_frozen and session.map.session_paused, "chapter settings close retains chapter and map pause")
    chapter._toggle_pause()
    chapter._act("break_seal")
    var chapter_disk := SAVE.read_save(session.save_path)
    check(chapter_disk.ok and chapter_disk.data.world_state.has("chapter_v2_west_forge") and chapter_disk.data.world_state.ui_foreign_marker == 47, "chapter autosave through new UI retains unrelated state")
    if resolution.x == 1280:
        await snapshot("09-章节")
    session.map.chapter_bridge.leave()
    await frames(7)
    check(session.page == "game" and not session.map.session_paused and session._layer.visible and not session.map.controls.is_processing_input(), "chapter return restores new UI input owner")
    session.map.has_axe = true
    session.map.player.can_axe = true
    await frames(4)
    await click(session.pass_button)
    await frames(8)
    var room: Node2D
    for child in root.get_children():
        if child != session and child.get_script() != null and child.get_script().resource_path == "res://combat/encounters_v2/encounter.gd": room = child
    check(is_instance_valid(room) and session.process_mode == Node.PROCESS_MODE_DISABLED, "actual pass button enters existing host bridge")
    if not is_instance_valid(room):
        finish()
        return
    check(not session._layer.visible and not session.hud.is_visible_in_tree(), "pass button hides the campaign HUD inside the encounter")
    check(room._status.is_visible_in_tree() and room._hint.is_visible_in_tree() and room._status.text.contains("生命"), "encounter shows its own life and controls HUD")
    check(room.player.can_axe and room.controls.prompt("axe_attack") == session.map.controls.prompt("axe_attack"), "hosted encounter retains axe ownership and binding")
    await key(KEY_E)
    await key(KEY_ESCAPE)
    check(room.controls.settings_open and room.paused, "hosted encounter owns its settings pause")
    var enemy_positions: Array = []
    for enemy in room.enemies: enemy_positions.append(enemy.position)
    await frames(8)
    var same := true
    for i in room.enemies.size(): same = same and enemy_positions[i] == room.enemies[i].position
    check(same, "hosted encounter settings freeze enemies")
    await key(KEY_ESCAPE)
    check(not room.paused, "hosted encounter settings resume its round")
    if resolution.x == 1280:
        await snapshot("10-山隘")
    await joy(JOY_BUTTON_BACK)
    await frames(8)
    check(not is_instance_valid(room) and session.visible and session.page == "game" and not session.map.player.controls_frozen, "hosted encounter Back restores new UI campaign")
    check(session._layer.visible and session.hud.is_visible_in_tree() and session.hud_task.is_visible_in_tree()
        and session.map.current_destination() == "upper_portal" and not session.map.objective.text.is_empty()
        and session.hud_task.text == "◆  " + session.map.objective.text, "Back restores the visible campaign objective HUD")
    session._save_and_title()
    await frames(4)
    session._continue_game()
    await frames(5)
    check(session.map.has_bow and session.map.has_axe and session.map.world_state.ui_foreign_marker == 47, "new UI save continue retains weapons and unrelated state")
    finish()
func finish() -> void:
    session.queue_free()
    await frames(3)
    print("UI_V2_INTEGRATION size=%s checks=%d failures=%d" % [resolution, checks, failures])
    quit(1 if failures else 0)
func snapshot(label: String) -> void:
    await frames(5)
    var visible := session.get_viewport_rect()
    if session._panel.visible:
        check(visible.encloses(session._panel.get_global_rect()) and visible.encloses(session.footer.get_global_rect()), label+" panel and fixed footer contained")
    if session.page == "game" and session._layer.visible:
        for button in [session._journey_button,session.pass_button,session.audio_button]:
            check(visible.encloses(button.get_global_rect()) and not button.get_global_rect().intersects(session.hud.get_global_rect()), label+" entry clear of HUD: "+button.text)
    if capture and DisplayServer.get_name() != "headless":
        await RenderingServer.frame_post_draw
        check(root.get_texture().get_image().save_png(out_dir+"%dx%d-%s.png" % [resolution.x,resolution.y,label]) == OK,label+" rendered screenshot saved")
func frames(count: int) -> void:
    for i in count:
        await physics_frame
        await process_frame
func key(code: int, down = null) -> void:
    for pressed in ([true,false] if down == null else [down]):
        var event := InputEventKey.new()
        event.keycode=code
        event.physical_keycode=code
        event.pressed=pressed
        Input.parse_input_event(event)
        await frames(2)
func joy(code: int) -> void:
    for pressed in [true,false]:
        var event := InputEventJoypadButton.new()
        event.button_index=code
        event.pressed=pressed
        Input.parse_input_event(event)
        await frames(2)
func click(button: Button) -> void:
    for pressed in [true,false]:
        var event := InputEventMouseButton.new()
        event.button_index=MOUSE_BUTTON_LEFT
        event.position=button.get_global_rect().get_center()
        event.pressed=pressed
        Input.parse_input_event(event)
        await frames(2)
func check(ok: bool,label: String) -> void:
    checks += 1
    if not ok: failures += 1
    print(("PASS: " if ok else "FAIL: ")+label)

