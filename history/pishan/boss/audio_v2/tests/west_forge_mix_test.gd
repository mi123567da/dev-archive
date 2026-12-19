extends SceneTree
## Real-time integration probe. Run with --display-driver headless --audio-driver WASAPI.
const SESSION := preload("res://maps/painted_session.tscn")
var capture := AudioEffectCapture.new()
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		failures += 1

func peak(label: String, duration := 0.28) -> float:
	await create_timer(duration).timeout
	var count := capture.get_frames_available()
	var value := 0.0
	if count > 0:
		for frame in capture.get_buffer(count):
			value = maxf(value, maxf(absf(frame.x), absf(frame.y)))
	print("Master %s: %d frames, %.2f dBFS" % [label, count, linear_to_db(value)])
	check(count > 0, "captured mixer frames")
	return value

func run() -> void:
	print("driver=", AudioServer.get_driver_name())
	var game := SESSION.instantiate()
	game.save_path = "user://west-forge-qa-%d.json" % Time.get_ticks_usec()
	root.add_child(game)
	game._start_new()
	var audio: Node = game.get_node("AudioBridge").audio
	audio.settings_path = game.save_path + ".settings"
	audio.set_volume("master", 1.0)
	audio.set_volume("sfx", 1.0)
	audio.set_muted(false)
	var map: Node = game.map
	var entry: Node = map.chapter_bridge
	map.has_bow = true
	map.world_state[entry.KEY] = {"version":1, "chapter_id":"west_forge_v35", "stage":"forging", "supports":["left","right"], "carrying":false, "hammer_hits":1}
	entry.enter()
	var ch: Node = entry.chapter
	var listener: Node = ch.get_node("WestForgeAudio")
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(0, capture)
	await create_timer(.4).timeout
	capture.clear_buffer()
	var fire := await peak("fire after restore")
	check(fire > .001 and listener.hammer.stream == null, "restored one hit silently; fire audible")
	audio.set_volume("sfx", .25)
	await create_timer(.12).timeout
	capture.clear_buffer()
	var quiet := await peak("quarter sfx")
	check(quiet < fire * .55, "sfx slider attenuates actual output")
	audio.set_volume("sfx", 1.0)
	audio.set_muted(true)
	await create_timer(.15).timeout
	capture.clear_buffer()
	check(await peak("muted") < .0001, "master mute")
	audio.set_muted(false)
	for cue in ["miss", "hit", "formed"]:
		var hot: bool = cue != "miss"
		while ch.hammer_cooldown > 0 or (hot and (ch.forge_phase < .4 or ch.forge_phase > .52)) or (not hot and ch.forge_phase > .2):
			await process_frame
		capture.clear_buffer()
		Input.action_press("interact")
		await physics_frame
		await physics_frame
		Input.action_release("interact")
		var struck := await peak(cue)
		check(listener.hammer.stream != null and listener.hammer.stream.resource_path.ends_with(cue + ".wav") and struck > fire * 1.5, "actual interaction selects audible " + cue)
	check(ch.state.stage == "axe_forged", "third hit forged axe")
	ch._toggle_pause()
	await create_timer(.15).timeout
	capture.clear_buffer()
	check(await peak("chapter pause") < .0001, "pause silences fire and tail")
	ch._toggle_pause()
	entry.leave()
	await process_frame
	await process_frame
	check(not is_instance_valid(listener), "chapter exit releases players")
	entry.enter()
	check(entry.chapter.get_node("WestForgeAudio").hammer.stream == null, "restored forged axe has no strike")
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0)-1)
	var path: String = game.save_path
	game.queue_free()
	await create_timer(.3).timeout
	check(AudioServer.get_bus_index("PishanV2_Sfx") == -1, "session exit releases bus")
	for file in [path, path + ".settings"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)
	print("WEST_FORGE_MIX failures=", failures)
	quit(1 if failures else 0)
