extends SceneTree
const PLAYER := preload("res://sword/sword_player_adapter.gd")
const SESSION := preload("res://maps/painted_session.tscn")
var checks := 0
var failures := 0
var samples: Array = []
var ticks := 0

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    print("USER_DATA_DIR=", OS.get_user_data_dir())
    var safe := OS.get_environment("PISHAN_STATE_TEST_APPDATA").replace("\\", "/")
    if safe.is_empty() or not OS.get_user_data_dir().replace("\\", "/").begins_with(safe+"/"):
        quit(2)
        return
    for action in ["move_left","move_right","move_down","jump","interact","sword","shoot","axe_attack"]:
        if not InputMap.has_action(action): InputMap.add_action(action)
    var world := Node2D.new()
    root.add_child(world)
    var floor_body := StaticBody2D.new()
    var col := CollisionShape2D.new()
    var shape := RectangleShape2D.new()
    shape.size = Vector2(2000,20)
    col.shape = shape
    floor_body.add_child(col)
    floor_body.position = Vector2(300,510)
    world.add_child(floor_body)
    var p := PLAYER.new()
    p.position = Vector2(300,500)
    p.can_shoot = true
    p.can_axe = true
    world.add_child(p)
    await _ticks(5)
    _check(p.bow_presentation.is_available() and p.bow_presentation.body_frames.size() == 6,"six H04 atlas frames and W02 load")
    p.bullet_fired.connect(func(bullet: Node2D):
        samples.append({"tick":ticks,"source_index":p.bow_presentation.visual_state().source_index,"time":p.bow_presentation.visual_state().time_s,"spawn":bullet.global_position-p.global_position,"facing":p.facing,"speed":bullet.SPEED,"lifetime":bullet.remaining})
    )
    for direction in [-1,1]:
        p.facing = direction
        p.fire()
        var state: Dictionary = p.bow_presentation.visual_state()
        _check(state.source_index == 3 and is_zero_approx(state.time_s),"actual fire t=0 selects release body and bow, facing %d" % direction)
        _check(not p.weapons_v2.visible,"owned idle axe hidden during bow, facing %d" % direction)
        _check(p.bow_presentation.body.texture == p.bow_presentation.body_frames[3] and not p.hero_rig.visible,"t=0 body matches W02 source frame, facing %d" % direction)
        _check(p.bow_presentation.position == Vector2(direction*27,-36) and signf(p.bow_presentation.scale.x) == -direction,"mirrored grip and origin, facing %d" % direction)
        var s: Dictionary = samples[-1]
        _check(s.spawn == Vector2(direction*27,-36) and s.speed == 650 and is_equal_approx(s.lifetime,1.7),"original projectile spawn/speed/lifetime, facing %d" % direction)
        await _ticks(12)
    _clear_bullets()
    p.fire_cooldown = 0.0
    samples.clear()
    Input.action_press("shoot")
    await _ticks(40)
    Input.action_release("shoot")
    _check(samples.size() >= 4,"held shoot creates repeated actual events")
    var intervals_ok := true
    var t0_ok := true
    for i in samples.size():
        t0_ok = t0_ok and samples[i].source_index == 3 and is_zero_approx(samples[i].time)
        if i > 0: intervals_ok = intervals_ok and samples[i].tick-samples[i-1].tick == 9
    _check(intervals_ok and p.FIRE_INTERVAL == 0.14,"60Hz repeat interval stays nine ticks for original 0.14 cooldown")
    _check(t0_ok,"every held-fire event retains immediate release frame")
    var frozen_state: Dictionary = p.bow_presentation.visual_state()
    p.controls_frozen = true
    await _ticks(2)
    _check(p.bow_presentation.visual_state() == frozen_state,"frozen controls retain exact bow/body phase")
    p.controls_frozen = false
    await _ticks(3)
    p.reset_air_jumps()
    _check(not p.bow_presentation.visible and p.hero_rig.visible,"reset/teleport clears transient body and bow")
    p.fire_cooldown = 0.0
    Input.action_press("jump")
    await _ticks(1)
    Input.action_release("jump")
    Input.action_press("shoot")
    await _ticks(2)
    Input.action_release("shoot")
    _check(not p.is_on_floor() and p.bow_presentation.visible and not p.hero_rig.visible,"real jump plus shoot displays combined H04/W02 in air")
    await _ticks(65)
    p.fire()
    p._sword_cooldown = 0.0
    p._swing_sword()
    _check(not p.weapons_v2.visible,"owned idle axe hidden during sword")
    _check(p._body_active and not p.bow_presentation.visible and p.sword_presentation.debug_state().running,"accepted sword replaces bow without duplicate body")
    p.fire()
    _check(not p._body_active and p.bow_presentation.visible and not p.sword_presentation.debug_state().running,"actual bow shot replaces sword without duplicate weapon")
    p.reset_air_jumps()
    p.weapons_v2._release_required = false
    p.weapons_v2.cooldown = 0.0
    p.weapons_v2.start_attack()
    _check(not p.bow_presentation.visible and p.hero_rig.visible,"axe start clears bow and retains existing hero action")
    world.queue_free()
    await _ticks(3)
    _check(get_nodes_in_group("h04_bow_presentation").is_empty(),"scene unload releases combined bow presentation")
    var session := SESSION.instantiate()
    session.save_path = "user://bow_combo_synthetic.json"
    root.add_child(session)
    await _ticks(6)
    session._start_new()
    var map: Node2D = session.map
    map.apply_campaign({"progress":{"has_bow":true},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{}})
    await _ticks(6)
    map.enter_trial()
    await _ticks(5)
    map.player.fire_cooldown = 0
    Input.action_press("shoot")
    await _ticks(2)
    Input.action_release("shoot")
    _check(map.player.bow_presentation.visible,"campaign trial uses the combined adapter")
    var before_pause: Dictionary = map.player.bow_presentation.visual_state()
    session._toggle_menu()
    await _ticks(3)
    _check(map.player.bow_presentation.visual_state() == before_pause,"campaign menu pause retains exact bow/body phase")
    session._toggle_menu()
    await _ticks(3)
    map.player.fire()
    map.trial.exit()
    await _ticks(3)
    _check(not map.player.bow_presentation.visible and map.player.hero_rig.visible,"trial exit resets body/bow")
    map.enter_trial()
    await _ticks(4)
    _check(not map.player.bow_presentation.visible,"retry starts without previous release pose")
    map.player.fire()
    session._save_and_title()
    session._continue_game()
    await _ticks(4)
    _check(not map.player.bow_presentation.visible and map.player.can_shoot and map.player.hero_rig.visible,"save/continue preserves ownership and clears transient bow")
    session.get_node("AudioBridge").audio.stop_scene()
    session.get_node("AudioBridge").set_physics_process(false)
    OS.delay_msec(80) # Give the audio thread one wall-time release interval in fixed-fps tests.
    session.queue_free()
    await _ticks(3)
    _check(get_nodes_in_group("h04_bow_presentation").is_empty(),"campaign unload leaves no bow nodes")
    print("BOW_COMBO checks=%d failures=%d" % [checks,failures])
    quit(1 if failures else 0)

func _clear_bullets() -> void:
    for b in get_nodes_in_group("bullet"): b.queue_free()

func _ticks(count: int) -> void:
    for i in count:
        await physics_frame
        await process_frame
        ticks += 1

func _check(ok: bool, description: String) -> void:
    checks += 1
    if ok: print("PASS: ",description)
    else:
        failures += 1
        printerr("FAIL: ",description)
