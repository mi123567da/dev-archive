extends Node
## All volumes are linear [0, 1]. Only this module's buses are changed.
signal settings_changed
signal sound_started(event_id: String)

const BUS_MASTER := &"PishanV2_Master"
const BUS_MUSIC := &"PishanV2_Music"
const BUS_SFX := &"PishanV2_Sfx"
const VOICE_COUNT := 12
const FADE_SECONDS := 0.8
@export var settings_path := "user://pishan_audio_v2.json"
var settings := {"master": 0.8, "music": 0.65, "sfx": 0.8, "muted": false}
var catalog: Dictionary = {}
var paused := false
var region := ""
var accepted := 0
var dropped := 0
var _clock := 0.0
var _last: Dictionary = {}
var _streams: Dictionary = {}
var _voices: Array[Dictionary] = []
var _banks: Array[Dictionary] = []
var _bank_index := -1
var _owns_buses := false
var _draining := false
var _music_cue: AudioStreamPlayer
var _music_duck := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_bus_index(BUS_MASTER) != -1:
		push_error("Audio v2 allows one service per SceneTree.")
		set_process(false)
		return
	for bus in [BUS_MASTER, BUS_MUSIC, BUS_SFX]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	AudioServer.set_bus_send(AudioServer.get_bus_index(BUS_MASTER), &"Master")
	for bus in [BUS_MUSIC, BUS_SFX]:
		AudioServer.set_bus_send(AudioServer.get_bus_index(bus), BUS_MASTER)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(BUS_MASTER), limiter)
	_owns_buses = true
	catalog = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio_v2/catalog.json"))
	for item in catalog.assets.values():
		var stream: AudioStream = load(item.path)
		if bool(item.get("loop", false)):
			stream = stream.duplicate()
			if stream is AudioStreamWAV:
				stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
				stream.loop_begin = 0
				stream.loop_end = int(round(float(item.seconds) * stream.mix_rate))
			elif stream is AudioStreamOggVorbis:
				stream.loop = true
		_streams[item.path] = stream
	for index in VOICE_COUNT:
		var player := AudioStreamPlayer.new()
		player.bus = BUS_SFX
		add_child(player)
		_voices.append({"player": player, "priority": 0, "time": -1.0, "menu": false})
	for index in 2:
		var players: Array[AudioStreamPlayer] = []
		for channel in [BUS_MUSIC, BUS_SFX]:
			var player := AudioStreamPlayer.new()
			player.bus = channel
			add_child(player)
			players.append(player)
		_banks.append({"players": players, "level": 0.0, "target": 0.0, "region": ""})
	_music_cue = AudioStreamPlayer.new()
	_music_cue.bus = BUS_MUSIC
	_music_cue.volume_db = -7.0
	add_child(_music_cue)
	load_settings()
	_apply_settings()

func _process(delta: float) -> void:
	_clock += delta
	if paused:
		return
	_music_duck = move_toward(_music_duck, 7.0 if _music_cue.playing else 0.0, delta * 18.0)
	for bank in _banks:
		bank.level = move_toward(float(bank.level), float(bank.target), delta / FADE_SECONDS)
		for player in bank.players:
			player.volume_db = linear_to_db(maxf(float(bank.level), 0.00001)) - 6.0
			if player.bus == BUS_MUSIC:
				player.volume_db -= _music_duck
			if bank.level == 0.0 and bank.target == 0.0:
				player.stop()

func play_event(event_id: String, allow_while_paused: bool = false) -> bool:
	if _draining or not _owns_buses or not catalog.events.has(event_id) or (paused and not allow_while_paused):
		dropped += 1
		return false
	var event: Dictionary = catalog.events[event_id]
	if _clock - float(_last.get(event_id, -999.0)) < float(event.cooldown):
		dropped += 1
		return false
	var slot: Dictionary = {}
	for voice in _voices:
		if not voice.player.playing:
			slot = voice
			break
	if slot.is_empty():
		for voice in _voices:
			if int(voice.priority) <= int(event.priority) and (slot.is_empty() or float(voice.time) < float(slot.time)):
				slot = voice
	if slot.is_empty():
		dropped += 1
		return false
	_last[event_id] = _clock
	var choices: Array = event.assets
	var item: Dictionary = catalog.assets[choices[accepted % choices.size()]]
	var player: AudioStreamPlayer = slot.player
	player.stop()
	player.stream = _streams[item.path]
	player.volume_db = float(event.gain_db)
	player.pitch_scale = 1.0
	player.stream_paused = false
	slot.priority = event.priority
	slot.time = _clock
	slot.menu = allow_while_paused
	player.play()
	accepted += 1
	sound_started.emit(event_id)
	return true

func play_music_cue(asset_id: String) -> bool:
	if _draining or not _owns_buses or paused or asset_id != "bow_acquired":
		return false
	if _music_cue.playing:
		return false
	_music_cue.stream = _streams[catalog.assets[asset_id].path]
	_music_cue.stream_paused = false
	_music_cue.play()
	sound_started.emit(asset_id)
	return true

func suppress_exploration_music() -> void:
	_music_cue.stop()
	_music_duck = 0.0
	for bank in _banks:
		if bank.region in ["foothill", "east_peak"]:
			for player in bank.players:
				player.stop()
			bank.level = 0.0
			bank.target = 0.0

func set_region(value: String) -> bool:
	if _draining or not catalog.get("regions", {}).has(value):
		return false
	if region == value:
		return true
	region = value
	for bank in _banks:
		bank.target = 0.0
	for index in _banks.size():
		if _banks[index].region == value:
			_bank_index = index
			_banks[index].target = 1.0
			for player in _banks[index].players:
				if not player.playing and not player.stream_paused:
					player.play()
			return true
	_bank_index = 1 - maxi(0, _bank_index)
	var incoming: Dictionary = _banks[_bank_index]
	var ids: Array = catalog.regions[value]
	for index in 2:
		var player: AudioStreamPlayer = incoming.players[index]
		player.stop()
		player.stream = _streams[catalog.assets[ids[index]].path]
		player.volume_db = -80.0
		player.play()
		player.stream_paused = paused
	incoming.region = value
	incoming.level = 0.0
	incoming.target = 1.0
	return true

func set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	_music_cue.stream_paused = value
	for bank in _banks:
		for player in bank.players:
			player.stream_paused = value
	for voice in _voices:
		if not voice.menu:
			voice.player.stream_paused = value

func stop_scene() -> void:
	_music_cue.stop()
	_music_duck = 0.0
	for voice in _voices:
		voice.player.stop()
	for bank in _banks:
		for player in bank.players:
			player.stop()
		bank.level = 0.0
		bank.target = 0.0
		bank.region = ""
	region = ""
	_last.clear()

func drain_for_exit() -> void:
	if not _owns_buses:
		return
	_draining = true
	set_process(false)
	stop_scene()
	# AudioServer retires stopped playbacks on the mixer, then releases them on the main thread.
	var tree := get_tree()
	var stopped_at := Time.get_ticks_usec()
	while Time.get_ticks_usec() - stopped_at < 250_000:
		await tree.process_frame
		var elapsed := (Time.get_ticks_usec() - stopped_at) / 1_000_000.0
		if AudioServer.get_time_since_last_mix() < elapsed:
			break
	# The driver timestamps the start of mixing. Let the server run its cleanup after that mix.
	await tree.process_frame
	await tree.process_frame

func set_volume(channel: String, value: float) -> void:
	if channel not in ["master", "music", "sfx"] or not is_finite(value):
		return
	settings[channel] = clampf(value, 0.0, 1.0)
	_apply_settings()
	settings_changed.emit()

func set_muted(value: bool) -> void:
	settings.muted = value
	_apply_settings()
	settings_changed.emit()

func _apply_settings() -> void:
	if not _owns_buses:
		return
	for channel in ["master", "music", "sfx"]:
		var bus_name: StringName = {"master": BUS_MASTER, "music": BUS_MUSIC, "sfx": BUS_SFX}[channel]
		var index := AudioServer.get_bus_index(bus_name)
		var volume := float(settings[channel])
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.00001)))
		AudioServer.set_bus_mute(index, volume == 0.0 or (channel == "master" and bool(settings.muted)))

func load_settings() -> Error:
	if not FileAccess.file_exists(settings_path):
		return ERR_FILE_NOT_FOUND
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(settings_path)) != OK:
		return ERR_PARSE_ERROR
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		return ERR_PARSE_ERROR
	for channel in ["master", "music", "sfx"]:
		var value: Variant = parsed.get(channel)
		if (value is float or value is int) and is_finite(float(value)):
			settings[channel] = clampf(float(value), 0.0, 1.0)
	if parsed.get("muted") is bool:
		settings.muted = parsed.muted
	_apply_settings()
	settings_changed.emit()
	return OK

func save_settings() -> Error:
	var temp := settings_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(settings))
	file.flush()
	file.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(settings_path))

func active_voice_count() -> int:
	var count := 0
	for voice in _voices:
		if voice.player.playing:
			count += 1
	return count

func _exit_tree() -> void:
	if _owns_buses:
		stop_scene()
		_music_cue.stream = null
		for voice in _voices:
			voice.player.stream = null
		for bank in _banks:
			for player in bank.players:
				player.stream = null
		_streams.clear()
		for bus in [BUS_SFX, BUS_MUSIC, BUS_MASTER]:
			var index := AudioServer.get_bus_index(bus)
			if index >= 0:
				AudioServer.remove_bus(index)
