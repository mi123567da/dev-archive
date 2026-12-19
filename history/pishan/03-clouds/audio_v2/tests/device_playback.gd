extends SceneTree
## Real-time playback through the selected OS driver, with an engine-output capture.
const SERVICE := preload("res://audio_v2/audio_service.gd")
var audio: Node
var recorder: AudioEffectRecord
var peak_db := -100.0
var failures := 0
var out := ProjectSettings.globalize_path("res://../evidence/")

func _initialize() -> void:
	_run.call_deferred()

func _process(_delta: float) -> bool:
	if is_instance_valid(audio):
		var index := AudioServer.get_bus_index(audio.BUS_MASTER)
		peak_db = maxf(peak_db, maxf(AudioServer.get_bus_peak_volume_left_db(index, 0), AudioServer.get_bus_peak_volume_right_db(index, 0)))
	return false

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func mark(label: String) -> void:
	print("PLAYBACK %.3f %s" % [Time.get_ticks_msec()/1000.0, label])

func _run() -> void:
	var driver := AudioServer.get_driver_name()
	print("AUDIO_DRIVER=", driver, " OUTPUT=", AudioServer.output_device)
	print("OUTPUT_DEVICES=", AudioServer.get_output_device_list())
	if driver == "Dummy":
		printerr("REAL AUDIO DEVICE UNAVAILABLE")
		quit(2)
		return
	audio = SERVICE.new()
	audio.settings_path = out + "device_settings.json"
	root.add_child(audio)
	audio.set_volume("master", 1.0)
	audio.set_volume("music", 1.0)
	audio.set_volume("sfx", 1.0)
	audio.set_muted(false)
	recorder = AudioEffectRecord.new()
	AudioServer.add_bus_effect(0, recorder)
	recorder.set_recording_active(true)
	print("RECORD_START=", Time.get_ticks_msec()/1000.0)
	var args := OS.get_cmdline_user_args()
	var phase := args[0] if not args.is_empty() else "sequence"
	if phase == "sequence":
		mark("individual sound sequence start")
		for id in audio.catalog.events:
			mark(id)
			audio.play_event(id)
			await _wait(1.0 if id != "victory" else 5.0)
	elif phase in ["mountain", "underworld"]:
		audio.set_region("mountain")
		if phase == "underworld":
			await _wait(1.0)
			mark("crossfade to Youming")
			audio.set_region("underworld")
		mark("full loop and second pass")
		await _wait(26.0)
		var position: float = audio._banks[audio._bank_index].players[0].get_playback_position()
		print("LOOP_POSITION=", position)
		if position < 0.1 or position > 4.5:
			failures += 1
	else:
		audio.set_region("mountain")
		await _wait(1.0)
		mark("pause")
		audio.set_paused(true)
		await _wait(1.0)
		mark("resume")
		audio.set_paused(false)
		await _wait(1.0)
		mark("mute")
		audio.set_muted(true)
		await _wait(1.0)
		audio.set_muted(false)
		mark("full-volume overlap stress")
		for index in 20:
			for id in audio.catalog.events:
				audio._last.erase(id)
				audio.play_event(id)
			await _wait(.025)
		await _wait(2.0)
		mark("12 synchronized high-priority voices limiter test")
		audio.stop_scene()
		for index in 12:
			audio._last.erase("victory")
			audio.play_event("victory")
		await _wait(2.0)
	mark("stop all scene audio")
	audio.stop_scene()
	await _wait(.4)
	recorder.set_recording_active(false)
	var recording := recorder.get_recording()
	var result := recording.save_to_wav(out + "device_" + phase + ".wav")
	print("RECORD_RESULT=", result, " PEAK_DB=", peak_db, " ACCEPTED=", audio.accepted, " DROPPED=", audio.dropped)
	var report := {"phase":phase,"failures":failures,"driver":driver,"output_device":AudioServer.output_device,"devices":Array(AudioServer.get_output_device_list()),"peak_meter_db":peak_db,"accepted":audio.accepted,"dropped":audio.dropped,"record_result":result,"subjective_listening":"Not available to the agent; actual device playback and engine bus recording performed, human tonal review still required."}
	var file := FileAccess.open(out + "device_" + phase + ".json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	quit(0 if result == OK and peak_db > -90 and peak_db < 0 and failures == 0 else 1)
