extends SceneTree
var session: Node2D
var checks := 0
var failures := 0
func _initialize() -> void:
    call_deferred("_run")
func _run() -> void:
    session = preload("res://ui_v2/pishan_ui.tscn").instantiate()
    session.save_path = "user://compat-probe.json"
    root.add_child(session)
    session._confirming_new = true
    session._start_new()
    await frames(8)
    var audio: Node = session.get_node("AudioBridge")
    audio._popup.popup_centered()
    await frames(3)
    check(session.map.session_paused and session.map.player.controls_frozen, "audio popup owns pause")
    var before: Vector2 = session.map.player.position
    Input.action_press("move_right")
    await frames(5)
    check(session.map.player.position.distance_to(before) < 0.01, "audio popup blocks polling movement")
    audio._popup.hide()
    await frames(4)
    check(session.map.player.controls_frozen, "audio close waits for held movement release")
    Input.action_release("move_right")
    await frames(5)
    session.map.has_bow = true
    session.map.player.can_shoot = true
    session.map.chapter_bridge.enter()
    await frames(5)
    check(session.map.chapter_bridge.active and session.map.session_paused, "chapter owns main map pause")
    session._toggle_menu()
    check(session.page == "game" and not session._menu_open, "journey cannot overlap chapter")
    await key(KEY_ESCAPE)
    check(session.map.controls.settings_open and session.page == "game", "chapter keeps native settings owner")
    await key(KEY_ESCAPE)
    check(session.map.session_paused and session.map.chapter_bridge.active, "closing chapter settings preserves main map pause")
    session.map.chapter_bridge.leave()
    await frames(5)
    check(not session.map.player.controls_frozen and session.page == "game", "chapter exit restores exploration")
    session.queue_free()
    await frames(3)
    print("UI_V2_COMPAT_PROBE checks=%d failures=%d" % [checks,failures])
    quit(1 if failures else 0)
func key(code: int) -> void:
    for pressed in [true,false]:
        var event := InputEventKey.new()
        event.keycode=code
        event.physical_keycode=code
        event.pressed=pressed
        Input.parse_input_event(event)
        await frames(2)
func frames(count: int) -> void:
    for i in count:
        await physics_frame
        await process_frame
func check(ok: bool,label: String) -> void:
    checks += 1
    if not ok: failures += 1
    print(("PASS: " if ok else "FAIL: ")+label)
