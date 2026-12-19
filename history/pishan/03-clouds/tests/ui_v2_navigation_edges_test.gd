extends SceneTree
var failures := 0
var checks := 0
func _initialize() -> void:
    call_deferred("run")
func run() -> void:
    var session := preload("res://maps/painted_session.tscn").instantiate()
    session.save_path = "user://navigation-edges.json"
    root.add_child(session)
    session._confirming_new = true
    session._start_new()
    await frames(6)
    session._open_audio()
    await frames(5)
    var audio: Node = session.get_node("AudioBridge").audio
    var path: String = audio.settings_path
    audio.settings_path = "user://missing-folder/audio.json"
    session._back()
    check(session.page == "audio" and session.audio_panel.status.text.contains("失败"), "audio failure remains visible in sound page")
    audio.settings_path = path
    if session.page == "audio": session._back()
    await frames(5)
    session._open_settings()
    await frames(3)
    var motion := InputEventJoypadMotion.new()
    motion.axis = JOY_AXIS_LEFT_Y
    motion.axis_value = 0.9
    Input.parse_input_event(motion)
    await frames(3)
    session._back()
    await frames(5)
    check(session.map.player.controls_frozen, "held vertical stick remains guarded after action release")
    motion = motion.duplicate()
    motion.axis_value = 0.0
    Input.parse_input_event(motion)
    await frames(5)
    check(not session.map.player.controls_frozen, "neutral stick releases world guard")
    session.map.has_bow = true
    session.map.player.can_shoot = true
    session._toggle_menu()
    await frames(4)
    for button in session.focus_buttons:
        if button.text == "山隘守关": button.grab_focus()
    var event := InputEventJoypadButton.new()
    event.button_index = JOY_BUTTON_A
    event.pressed = true
    Input.parse_input_event(event)
    await frames(4)
    check(session.map.player.controls_frozen, "held A confirm keeps world frozen before pass entry")
    event = event.duplicate()
    event.pressed = false
    Input.parse_input_event(event)
    await frames(6)
    var room: Node2D
    for child in root.get_children():
        if child != session and child.get_script() != null and child.get_script().resource_path == "res://combat/encounters_v2/encounter.gd": room = child
    check(is_instance_valid(room) and session.process_mode == Node.PROCESS_MODE_DISABLED, "gamepad A opens pass after releasing menu confirm")
    if is_instance_valid(room):
        room.queue_free()
        await frames(4)
    session.queue_free()
    await frames(4)
    print("UI_V2_NAVIGATION_EDGES checks=%d failures=%d" % [checks,failures])
    quit(1 if failures else 0)
func frames(count: int) -> void:
    for i in count:
        await physics_frame
        await process_frame
func check(ok: bool,label: String) -> void:
    checks += 1
    if not ok: failures += 1
    print(("PASS: " if ok else "FAIL: ")+label)
