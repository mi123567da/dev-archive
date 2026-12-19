extends SceneTree
## Exercise the production session and capture the actual music bus output.
const SESSION := preload("res://maps/painted_session.tscn")
const SAVE := preload("res://maps/painted_save.gd")
var failures := 0
var checks := 0
var events: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: " + label)
	else:
		failures += 1
		printerr("FAIL: " + label)

func wait_frames(count: int = 4) -> void:
	for i in count:
		await physics_frame
		await process_frame

func output_peak(capture: AudioEffectCapture) -> float:
	var data := capture.get_buffer(capture.get_frames_available())
	var peak := 0.0
	for sample in data:
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	return peak

func run() -> void:
	print("AUDIO_DRIVER=", AudioServer.get_driver_name(), " DEVICE=", AudioServer.output_device)
	var session := SESSION.instantiate()
	var session_save_path := "user://mountain_score_test_%d.json" % OS.get_process_id()
	session.save_path = session_save_path
	root.add_child(session)
	var map: Node = session.map
	var bridge: Node = session.get_node("AudioBridge")
	var audio: Node = bridge.audio
	audio.sound_started.connect(func(id: String): events.append(id))
	session._confirm_new()
	if session._dialog.visible:
		session._dialog.confirmed.emit()
		session._dialog.hide()
	map.player.set_physics_process(false)
	map.player.global_position = map.landmarks.spawn
	audio.set_muted(false)
	audio.set_volume("master", 1.0)
	audio.set_volume("music", 1.0)
	audio.set_volume("sfx", 0.0)
	await wait_frames()
	check(audio.region == "foothill", "real mountain spawn selects foothill theme")
	var capture := AudioEffectCapture.new()
	var music_bus := AudioServer.get_bus_index(audio.BUS_MUSIC)
	AudioServer.add_bus_effect(music_bus, capture)
	await create_timer(1.3).timeout
	var peak := output_peak(capture)
	print("FOOTHILL_OUTPUT_PEAK=", peak)
	check(peak > .001, "decoded foothill OGG reaches real engine music bus")
	var bank: int = audio._bank_index
	var foothill: AudioStreamPlayer = audio._banks[bank].players[0]
	var foothill_position := foothill.get_playback_position()
	await create_timer(.2).timeout
	check(audio._bank_index == bank and foothill.get_playback_position() > foothill_position + .08, "same location advances the theme without restarting")
	map.player.global_position = map.landmarks.bow
	await wait_frames()
	check(audio.region == "east_peak", "real east peak anchor selects developing theme")
	await create_timer(1.1).timeout
	capture.clear_buffer()
	await create_timer(.5).timeout
	peak = output_peak(capture)
	print("EAST_OUTPUT_PEAK=", peak)
	check(peak > .001, "east theme produces non-silent bus output")
	var music: AudioStreamPlayer = audio._banks[audio._bank_index].players[0]
	check(music.stream is AudioStreamOggVorbis and music.stream.loop, "OGG loop enabled through catalog")
	music.seek(47.5)
	await create_timer(1.2).timeout
	check(music.playing and music.get_playback_position() < 2.0, "48 second OGG actually wraps and continues playing")
	# Use the actual landmark interaction, not a fabricated audio event.
	map._on_interact()
	await wait_frames()
	check(map.has_bow and events.count("bow_acquired") == 1, "actual bow pickup starts musical phrase once")
	check(audio._music_cue.playing and audio._music_cue.bus == audio.BUS_MUSIC, "pickup phrase uses music bus, not SFX voice pool")
	await create_timer(.5).timeout
	check(audio._music_duck > 6.0, "pickup phrase ducks background music")
	map._on_interact()
	await wait_frames()
	check(events.count("bow_acquired") == 1, "repeated bow landmark interaction does not retrigger pickup phrase")
	session._toggle_menu()
	await wait_frames()
	var position: float = audio._music_cue.get_playback_position()
	capture.clear_buffer()
	await create_timer(.25).timeout
	peak = output_peak(capture)
	print("PAUSE_OUTPUT_PEAK=", peak)
	check(audio._music_cue.stream_paused and absf(audio._music_cue.get_playback_position() - position) < .08, "journey pause freezes pickup phrase")
	check(peak < .0001, "journey pause silences music bus")
	session._toggle_menu()
	await wait_frames()
	check(not audio._music_cue.stream_paused and audio._music_cue.playing, "resume continues pickup phrase")
	# Save at the real bow landmark even though player physics is disabled in this probe.
	map.checkpoint_keys.mountain = "bow"
	map.player.interact_requested.emit()
	check(audio.active_voice_count() > 0, "interaction leaves a voice active before returning to title")
	session._toggle_menu()
	await wait_frames()
	session._save_and_title()
	await wait_frames()
	check(session.page == "title" and not audio._music_cue.playing and audio.region.is_empty(), "return to title discards the previous journey's music")
	check(audio.active_voice_count() == 0, "return to title stops the previous journey's sound effects")
	capture.clear_buffer()
	await create_timer(.25).timeout
	peak = output_peak(capture)
	print("TITLE_OUTPUT_PEAK=", peak)
	check(peak < .0001, "title music bus is silent")
	session._continue_game()
	await wait_frames()
	check(session.page == "game" and map.has_bow and audio.region == "east_peak", "Continue restores the east peak and bow")
	check(not audio._music_cue.playing and events.count("bow_acquired") == 1, "Continue does not resume or retrigger the old pickup phrase")
	session._toggle_menu()
	session._save_and_title()
	await wait_frames()
	session._confirm_new()
	session._dialog.confirmed.emit()
	session._dialog.hide()
	await wait_frames()
	map.player.global_position = map.landmarks.bow
	await wait_frames()
	map._on_interact()
	await wait_frames()
	check(audio._music_cue.playing and events.count("bow_acquired") == 2, "a new journey can play its own pickup phrase")
	map.checkpoint_keys.mountain = "bow"
	check(session._save_current(), "save the east peak checkpoint for a fresh session")
	var east_save: Dictionary = SAVE.read_save(session_save_path).data
	audio.set_volume("music", 0.0)
	check(AudioServer.is_bus_mute(music_bus), "existing music slider mutes themes and pickup phrase")
	audio.set_volume("music", 1.0)
	map.enter_sword_trial()
	await wait_frames()
	check(map.trial_active and audio.region == "mountain", "real sword encounter retains original mountain music")
	check(not audio._music_cue.playing, "combat immediately stops pickup phrase")
	var exploration_playing := false
	for item in audio._banks:
		if item.region in ["foothill", "east_peak"]:
			exploration_playing = exploration_playing or item.players[0].playing
	check(not exploration_playing, "no new exploration music remains playing during combat")
	map._active_encounter.exit()
	# A just-loaded campaign still has its normal portal cooldown.
	await create_timer(.85).timeout
	map._transfer_portal("upper_portal")
	await wait_frames()
	check(audio.region == "underworld", "actual portal preserves original Youming region")
	music = audio._banks[audio._bank_index].players[0]
	check(music.stream is AudioStreamWAV, "Youming still uses original WAV music")
	check(not audio._music_cue.playing, "no pickup phrase leaks into Youming")
	audio.set_volume("sfx", 1.0)
	var sfx_capture := AudioEffectCapture.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index(audio.BUS_SFX), sfx_capture)
	var teleport_count := events.count("teleport")
	check(teleport_count > 0, "portal starts the transfer sound")
	map.set_map_open(true)
	await wait_frames()
	sfx_capture.clear_buffer()
	await create_timer(.15).timeout
	peak = output_peak(sfx_capture)
	print("PORTAL_MAP_PAUSE_PEAK=", peak)
	check(audio.paused and peak < .0001, "opening overview freezes the active transfer sound")
	map.set_map_open(false)
	await wait_frames()
	sfx_capture.clear_buffer()
	await create_timer(.15).timeout
	check(output_peak(sfx_capture) > .001 and events.count("teleport") == teleport_count, "closing overview restores SFX without retriggering teleport")
	session.queue_free()
	await wait_frames()
	check(AudioServer.get_bus_index("PishanV2_Master") == -1, "session unload releases owned audio buses")
	check(SAVE.write_save(east_save, session_save_path), "restore the saved east peak checkpoint after the portal check")
	var reloaded := SESSION.instantiate()
	reloaded.save_path = session_save_path
	root.add_child(reloaded)
	var reloaded_audio: Node = reloaded.get_node("AudioBridge").audio
	var pickups: Array[String] = []
	reloaded_audio.sound_started.connect(func(id: String): pickups.append(id))
	await wait_frames()
	reloaded._continue_game()
	await wait_frames()
	check(reloaded.map.has_bow and reloaded_audio.region == "east_peak" and pickups.count("bow_acquired") == 0, "loading a bow save from a fresh title does not play the pickup phrase")
	await reloaded_audio.drain_for_exit()
	reloaded.queue_free()
	await wait_frames()
	DirAccess.remove_absolute(session_save_path)
	var audition: Node = load("res://audio_v2/audition.tscn").instantiate()
	root.add_child(audition)
	await create_timer(.3).timeout
	check(audition.audio.region == "foothill", "audition UI starts with new foothill theme")
	audition.queue_free()
	await create_timer(.2).timeout
	check(AudioServer.get_bus_index("PishanV2_Master") == -1, "audition unload releases audio service")
	print("MOUNTAIN_SCORE checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
