extends SceneTree
const PLAYER := preload("res://sword/sword_player_adapter.gd")
const ENCOUNTER := preload("res://combat/encounters_v2/encounter.tscn")
const SESSION := preload("res://maps/painted_session.tscn")
var output := ""
var vp: SubViewport
var captures: Array = []

func _initialize() -> void:
    root.unfocusable = true
    root.hide()
    _run.call_deferred()

func _run() -> void:
    output = OS.get_cmdline_user_args()[0]
    DirAccess.make_dir_recursive_absolute(output)
    print("USER_DATA_DIR=",OS.get_user_data_dir())
    for action in ["move_left","move_right","move_down","jump","interact","sword","shoot","axe_attack"]:
        if not InputMap.has_action(action): InputMap.add_action(action)
    vp = SubViewport.new()
    vp.size = Vector2i(1800,900)
    vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    var world := Node2D.new()
    vp.add_child(world)
    var bg := Polygon2D.new()
    bg.polygon = PackedVector2Array([Vector2.ZERO,Vector2(1800,0),Vector2(1800,900),Vector2(0,900)])
    bg.color = Color("35444f")
    world.add_child(bg)
    var actors: Array = []
    for i in 6:
        var actor := PLAYER.new()
        actor.position = Vector2((i%3)*600+350,floori(float(i)/3)*450+400)
        actor.scale = Vector2(4,4)
        world.add_child(actor)
        actor.set_physics_process(false)
        actor.bow_presentation.play("bow_prepare")
        actor.bow_presentation._on_frame_sampled({"index":i,"nocked_arrow":i<3,"string_nock_px":[[289.81,256],[352.6,256],[373.99,256],[274.285,256],[312.58,256],[286.015,256]][i]})
        actor.bow_presentation._sprite.texture = actor.bow_presentation._textures[actor.bow_presentation._root+"bow_flex/bow_flex_%02d.png"%i]
        actor.hero_rig.hide()
        actors.append(actor)
        var label := Label.new()
        label.text = "H04 + W02 | source frame %d | 4x QA"%i
        label.position = Vector2((i%3)*600+20,floori(float(i)/3)*450+15)
        world.add_child(label)
    for direction in [-1,1]:
        for i in actors.size():
            var actor: CharacterBody2D = actors[i]
            actor.position.x=(i%3)*600+(350 if direction<0 else 250)
            actor.bow_presentation.sync_direction(direction)
        await _capture("atlas-six-"+("left" if direction<0 else "right")+".png")
    world.queue_free()
    await _ticks(2)
    vp.size = Vector2i(1600,900)
    var session := SESSION.instantiate()
    session.save_path = "user://bow_gpu_synthetic.json"
    vp.add_child(session)
    await _ticks(6)
    session._start_new()
    session.map.apply_campaign({"progress":{"has_bow":true,"has_axe":true},"checkpoints":{"mountain":"spawn","underworld":"underworld_portal"},"active_region":"mountain","world_state":{}})
    await _ticks(8)
    var map: Node2D = session.map
    map.enter_trial()
    await _ticks(25)
    var p: CharacterBody2D = map.player
    var camera: Camera2D = Camera2D.new()
    camera.zoom = Vector2(3,3)
    camera.position = p.global_position+Vector2(0,-40)
    map.trial.add_child(camera)
    camera.make_current()
    for direction in [-1,1]:
        p.facing=direction
        p.fire_cooldown=0
        Input.action_press("shoot")
        await _ticks(2)
        Input.action_release("shoot")
        print("GROUND_DIAG=",JSON.stringify({"facing":direction,"on_floor":p.is_on_floor(),"position":str(p.position),"bow":p.bow_presentation.visual_state()}))
        await _capture("campaign-ground-"+("left" if direction<0 else "right")+".png")
        await _ticks(12)
    for direction in [-1,1]:
        p.facing=direction
        Input.action_press("jump")
        await _ticks(1)
        Input.action_release("jump")
        p.fire_cooldown=0
        Input.action_press("shoot")
        await _ticks(2)
        Input.action_release("shoot")
        camera.position=p.global_position+Vector2(0,-30)
        print("AIR_DIAG=",JSON.stringify({"facing":direction,"on_floor":p.is_on_floor(),"position":str(p.position),"bow":p.bow_presentation.visual_state()}))
        await _capture("campaign-air-"+("left" if direction<0 else "right")+".png")
        await _ticks(65)
    p._sword_cooldown=0
    Input.action_press("sword")
    await _ticks(1)
    Input.action_release("sword")
    camera.position=p.global_position+Vector2(0,-40)
    await _capture("campaign-sword.png")
    session.get_node("AudioBridge").audio.stop_scene()
    session.queue_free()
    await _ticks(3)
    var encounter := ENCOUNTER.instantiate()
    encounter.auto_save=false
    vp.add_child(encounter)
    await _ticks(5)
    encounter.retry()
    await _ticks(5)
    var ep: CharacterBody2D=encounter.player
    ep.can_axe=true
    await _ticks(3) # Existing acquisition/release gate must observe an unpressed tick.
    var ec:=Camera2D.new()
    ec.position=ep.global_position+Vector2(0,-40)
    ec.zoom=Vector2(3,3)
    encounter.battlefield.add_child(ec)
    ec.make_current()
    Input.action_press("axe_attack")
    await _ticks(22)
    Input.action_release("axe_attack")
    if ep.weapons_v2.attack_count != 1 or ep.bow_presentation.visible:
        printerr("FAIL: actual axe input must start one attack with bow hidden")
        quit(1)
        return
    print("AXE_DIAG=",JSON.stringify({"phase":ep.weapons_v2.phase,"attacks":ep.weapons_v2.attack_count,"visible":ep.weapons_v2.visible,"bow_visible":ep.bow_presentation.visible}))
    await _capture("encounter-axe.png")
    encounter.queue_free()
    await _ticks(3)
    var f:=FileAccess.open(output.path_join("capture-manifest.json"),FileAccess.WRITE)
    f.store_string(JSON.stringify(captures,"\t"))
    f.close()
    print("GPU_CAPTURE count=",captures.size())
    quit(0)

func _capture(name: String) -> void:
    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    var img:=vp.get_texture().get_image()
    var result:=img.save_png(output.path_join(name))
    captures.append({"file":name,"size":vp.size,"save_result":result})
    print("CAPTURE=",name," code=",result)

func _ticks(count: int) -> void:
    for i in count:
        await physics_frame
        await process_frame
