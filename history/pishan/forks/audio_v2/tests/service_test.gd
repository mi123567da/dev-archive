extends SceneTree
const SERVICE := preload("res://audio_v2/audio_service.gd")
const PANEL := preload("res://audio_v2/volume_panel.gd")
var failures := 0
var checks := 0
var audio: Node
var path := ProjectSettings.globalize_path("res://../evidence/test_settings.json")

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: " + label)
	else:
		print("PASS: " + label)

func _run() -> void:
	var before_buses := AudioServer.bus_count
	var original_master := AudioServer.get_bus_volume_db(0)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	audio = SERVICE.new()
	audio.settings_path = path
	root.add_child(audio)
	await process_frame
	check(AudioServer.bus_count == before_buses + 3, "three owned buses created")
	check(AudioServer.get_bus_volume_db(0) == original_master, "shared Master untouched")
	var required_events := ["footstep", "jump", "land", "bow", "arrow_hit", "sword_hit",
		"axe_hit", "hurt", "interact", "teleport", "victory",
		"dash", "sword_combo_2", "sword_combo_3", "crawl"]
	var missing_events: Array[String] = []
	for event_id in required_events:
		if not audio.catalog.events.has(event_id):
			missing_events.append(event_id)
	check(missing_events.is_empty() and audio.catalog.events.size() == required_events.size(),
		"all required event families present")
	for id in audio.catalog.assets:
		var asset: Dictionary = audio.catalog.assets[id]
		check(ResourceLoader.exists(asset.path), "asset loads: " + id)
	check(audio.set_region("mountain"), "Huashan starts")
	await create_timer(.95).timeout
	check(is_equal_approx(float(audio._banks[audio._bank_index].level), 1.0), "region fade reaches target")
	var bank: int = audio._bank_index
	check(audio.set_region("mountain") and audio._bank_index == bank, "same region does not restart")
	check(not audio.set_region("missing"), "unknown region rejected")
	audio.set_volume("master", 0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.BUS_MASTER)), "zero master is true silence")
	audio.set_volume("master", 1.5)
	check(audio.settings.master == 1.0, "volume clamps to 1")
	audio.set_volume("music", -1)
	check(audio.settings.music == 0.0 and AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.BUS_MUSIC)), "music zero mutes only music bus")
	audio.set_volume("sfx", .37)
	check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(audio.BUS_SFX)), .37), "SFX slider changes audible bus gain")
	audio.set_volume("sfx", NAN)
	check(audio.settings.sfx == .37, "non-finite gain rejected")
	audio.set_muted(true)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.BUS_MASTER)), "mute engages owned master")
	check(audio.save_settings() == OK, "settings saved atomically")
	audio.set_muted(false)
	audio.set_volume("sfx", .8)
	check(audio.load_settings() == OK and audio.settings.sfx == .37 and audio.settings.muted, "saved values restore")
	var bad := FileAccess.open(path, FileAccess.WRITE)
	bad.store_string("{bad json")
	bad.close()
	check(audio.load_settings() == ERR_PARSE_ERROR and audio.settings.sfx == .37, "corrupt file preserves current settings")
	bad = FileAccess.open(path, FileAccess.WRITE)
	bad.store_string('{"sfx":"wrong", "music":99, "muted":"false"}')
	bad.close()
	audio.load_settings()
	check(audio.settings.sfx == .37 and audio.settings.music == 1.0 and audio.settings.muted, "bad types ignored and numeric values clamped")
	audio.settings_path = path + "/missing/settings.json"
	check(audio.save_settings() != OK, "unwritable settings error is returned")
	audio.settings_path = path
	audio.set_muted(false)
	audio.set_volume("music", .65)
	audio.set_paused(true)
	check(not audio.play_event("jump"), "paused gameplay event rejected")
	check(audio.play_event("interact", true), "explicit menu sound can play while paused")
	for player in audio._banks[audio._bank_index].players:
		check(player.stream != null and player.stream_paused, "active background player suspended")
	var level_before: float = audio._banks[bank].level
	await create_timer(.15).timeout
	check(audio._banks[bank].level == level_before, "pause freezes crossfade clock")
	audio.set_paused(false)
	check(audio.play_event("jump"), "resume accepts new gameplay sound")
	check(not audio.play_event("jump"), "same-frame duplicate is suppressed")
	check(not audio.play_event("not_an_event"), "unknown event rejected")
	audio.stop_scene()
	for index in 100:
		for id in audio.catalog.events:
			audio._last.erase(id)
			audio.play_event(id)
	check(audio.active_voice_count() <= 12, "1100 requests stay inside 12-voice pool")
	check(audio.dropped > 0, "priority/cooldown drops are counted")
	audio.set_region("underworld")
	await create_timer(1.0).timeout
	check(audio.region == "underworld", "Youming transition completes")
	check(not audio._banks[1-audio._bank_index].players[0].playing, "faded previous music stops")
	var panel := PANEL.new()
	panel.configure(audio)
	root.add_child(panel)
	panel.sliders.music.value = 21
	check(is_equal_approx(audio.settings.music, .21), "actual UI slider updates service")
	panel.mute.button_pressed = true
	check(audio.settings.muted, "actual UI checkbox controls mute")
	panel._save()
	check(panel.status.text == "声音设置已保存。", "actual UI confirms persistence")
	panel.queue_free()
	audio.stop_scene()
	check(audio.active_voice_count() == 0 and audio.region.is_empty(), "scene exit clears all voices and region")
	audio.queue_free()
	await process_frame
	check(AudioServer.bus_count == before_buses, "owned buses removed without leaking")
	check(AudioServer.get_bus_volume_db(0) == original_master, "shared Master still unchanged after unload")
	await create_timer(.15).timeout
	print("AUDIO_SERVICE checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
