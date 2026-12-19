extends Node

const SFX_BUS: StringName = &"PishanV2_Sfx"
const MUSIC_BUS: StringName = &"PishanV2_Music"
const MOUNTAIN: AudioStreamWAV = preload("res://assets/audio_v2/huashan_music.wav")
const JUMP: AudioStream = preload("res://assets/audio_v2/jump.wav")
const BOW: AudioStream = preload("res://assets/audio_v2/bow.wav")
const AIR: AudioStream = preload("res://assets/audio_v2/dash_whiff.wav")
const HURT: AudioStream = preload("res://assets/audio_v2/hurt.wav")

enum Lane { FOOT, HAND, CONTACT, QIN, BELL, CALL, REPLY, STORM }
enum Tone { DRUM, RIM, WOOD, QIN, BRONZE, THUNDER }

const RATE: int = 16000
const STEP_FRAMES: int = 3000
const FRAMES: Array[int] = [STEP_FRAMES * 3, STEP_FRAMES, 1920, 13200, 14400, 19200]
const GROUND: String = (
	"D.....r.D.....r." + "D.....r.....D..."
	+ "D.....r.D....D.." + "....D.....r.r..."
	+ "D.....r.D.....r." + "D...r.....D....."
	+ "D.....r.D...r..." + "D.....D.....r.r."
)
const SURGE: String = (
	"...r.r....r.r..r" + "..r.D....r.r..rr"
	+ "...r.r....D....r" + "D......rr....rrr"
	+ "...r.D....r.r..r" + "..rr..D......r.r"
	+ "...r.r....r..rr." + "...D....r.rr.r.r"
)
const PULSES: Array[float] = [0.0, 0.39, 0.68, 0.87]
const THREATS: Array[int] = [Lane.CALL, Lane.REPLY, Lane.STORM]

static var _tones: Dictionary[int, AudioStreamWAV] = {}

var _duel: Node
var _voices: Array[AudioStreamPlayer2D] = []
var _tracks: Array[AudioStreamPlayer] = []
var _theme: AudioStreamPlayer
var _ground: AudioStreamPlayer
var _surge: AudioStreamPlayer
var _running: bool = false
var _ending: bool = false
var _rage: bool = false
var _level: float = 0.0
var _layer: float = 0.0
var _pulse: int = 0
var _bolt: bool = false
var _double: bool = false
var _first_pan: float = 0.0
var _second_pan: float = 0.0
var _traveling: bool = false


func _ready() -> void:
	if process_mode == Node.PROCESS_MODE_INHERIT:
		process_mode = Node.PROCESS_MODE_PAUSABLE
	if get_parent().has_method(&"charge"):
		_duel = get_parent()
	for index: int in Lane.size():
		var voice: AudioStreamPlayer2D = AudioStreamPlayer2D.new()
		voice.bus = SFX_BUS
		voice.area_mask = 0
		voice.attenuation = 0.0
		voice.max_distance = 100000.0
		add_child(voice)
		_voices.append(voice)
	var mountain: AudioStreamWAV = MOUNTAIN.duplicate() as AudioStreamWAV
	mountain.loop_mode = AudioStreamWAV.LOOP_FORWARD
	mountain.loop_end = roundi(mountain.get_length() * mountain.mix_rate)
	_theme = _music_player(mountain)
	_ground = _music_player(_pattern(GROUND))
	_surge = _music_player(_pattern(SURGE))
	set_physics_process(false)


func _music_player(stream: AudioStreamWAV) -> AudioStreamPlayer:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.bus = MUSIC_BUS
	player.stream = stream
	player.volume_db = -80.0
	add_child(player)
	_tracks.append(player)
	return player


func set_paused(value: bool) -> void:
	if value == (process_mode == Node.PROCESS_MODE_DISABLED):
		return
	process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_PAUSABLE
	var frozen: bool = value or (is_inside_tree() and get_tree().paused)
	for player: AudioStreamPlayer in _tracks:
		player.stream_paused = frozen
	for voice: AudioStreamPlayer2D in _voices:
		voice.stream_paused = frozen


func cue(id: String) -> void:
	if not is_inside_tree() or not can_process():
		return
	if id == "intro":
		_begin()
		return
	if _ending:
		return
	match id:
		"jump":
			_play(Lane.FOOT, JUMP, -15.0, 1.14)
		"shot":
			_play(Lane.HAND, BOW, -13.0, 1.08)
			_play(Lane.QIN, _tone(Tone.QIN), -19.0, 1.5)
		"slash":
			_play(Lane.HAND, AIR, -15.0, 1.62)
		"charge":
			_start_tell()
		"thunder":
			_pulse = 0
			_traveling = false
			_play(Lane.STORM, _tone(Tone.THUNDER), -8.0, 1.0, _first_pan)
			if _double:
				_play(Lane.REPLY, _tone(Tone.THUNDER), -13.0, 1.16, _second_pan)
		"wave":
			_pulse = 0
			_traveling = true
			var duration: float = float(_duel.get(&"duration")) if _duel != null else 1.36
			_play(Lane.STORM, AIR, -11.0, AIR.get_length() / maxf(0.52, duration), 1.0)
			_play(Lane.CALL, _tone(Tone.DRUM), -10.0, 0.91, 0.85)
		"hit":
			_play(Lane.CONTACT, _tone(Tone.WOOD), -9.0, 1.46, 0.58)
		"perfect":
			_traveling = false
			_voices[Lane.STORM].stop()
			_play(Lane.BELL, _tone(Tone.BRONZE), -9.0, 1.5)
			_play(Lane.QIN, _tone(Tone.QIN), -13.0, 2.0)
		"damage":
			_play(Lane.CONTACT, HURT, -11.0, 0.9)
		"rage":
			_rage = true
			_play(Lane.CALL, _tone(Tone.DRUM), -9.0, 0.76, 0.6)
			_play(Lane.BELL, _tone(Tone.BRONZE), -14.0, 0.5, 0.45)
		"win", "lost":
			_ending = true
			_pulse = 0
			_traveling = false
			if id == "win":
				_play(Lane.QIN, _tone(Tone.QIN), -10.0, 1.5)
				_play(Lane.BELL, _tone(Tone.BRONZE), -12.0, 1.0)
			else:
				_play(Lane.QIN, _tone(Tone.QIN), -12.0, 0.67)


func _begin() -> void:
	if _running and not _ending and _theme.playing:
		return
	for voice: AudioStreamPlayer2D in _voices:
		voice.stop()
	_running = true
	_ending = false
	_rage = false
	_traveling = false
	_pulse = 0
	_first_pan = 0.0
	_double = false
	_level = 0.0
	_layer = 0.0
	var music_available: bool = AudioServer.get_bus_index(MUSIC_BUS) >= 0
	for player: AudioStreamPlayer in _tracks:
		player.stop()
		player.volume_db = -80.0
		if music_available:
			player.play()
	_play(Lane.QIN, _tone(Tone.QIN), -12.0, 1.0)
	set_physics_process(true)


func _start_tell() -> void:
	_bolt = _duel != null and _duel.get(&"beat") == "tell_bolt"
	_double = false
	_first_pan = 0.88
	if _bolt:
		var marks: PackedFloat32Array = _duel.get(&"x_marks")
		_first_pan = _lane_pan(marks[0]) if not marks.is_empty() else 0.0
		_double = marks.size() > 1
		if _double:
			_second_pan = _lane_pan(marks[1])
	_pulse = 0
	_warn()


func _warn() -> void:
	var reply: bool = _double and _pulse % 2 == 1
	var lane: Lane = Lane.REPLY if reply else Lane.CALL
	if _bolt:
		var pitch: float = (1.25 if reply else 1.0) + _pulse * 0.08
		_play(lane, _tone(Tone.BRONZE), -15.0, pitch, _second_pan if reply else _first_pan)
	else:
		_play(lane, _tone(Tone.WOOD), -10.0, 0.78 + _pulse * 0.1, _first_pan)
	_pulse += 1


func _physics_process(delta: float) -> void:
	if not _tones.has(Tone.BRONZE):
		_tone(Tone.BRONZE)
	elif not _tones.has(Tone.THUNDER):
		_tone(Tone.THUNDER)
	if _duel != null:
		if _pulse > 0 and _pulse < PULSES.size():
			var remaining: float = float(_duel.get(&"timer"))
			if remaining <= float(_duel.get(&"duration")) * (1.0 - PULSES[_pulse]):
				_warn()
		if _traveling:
			_traveling = _duel.get(&"beat") == "wave"
			if _traveling:
				_pan(_voices[Lane.STORM], _lane_pan(float(_duel.get(&"wave_x"))))
	var target: float = 0.0 if _ending else (0.52 if _pulse > 0 else 1.0)
	var pressure: float = 1.0 if _rage else 0.0
	if _ending:
		for lane: int in THREATS:
			_voices[lane].volume_db -= delta * 46.0
	elif _level == target and _layer == pressure:
		return
	_level = move_toward(_level, target, delta * (1.1 if _ending else 3.5))
	_layer = move_toward(_layer, pressure, delta * 1.4)
	_theme.volume_linear = _level * (0.32 - 0.09 * _layer)
	_ground.volume_linear = _level * 0.28
	_surge.volume_linear = _level * _layer * 0.21
	if _ending and _level == 0.0:
		for player: AudioStreamPlayer in _tracks:
			player.stop()
		for lane: int in THREATS:
			_voices[lane].stop()
		_running = false
		set_physics_process(false)


func _lane_pan(mark: float) -> float:
	return clampf((mark - 412.0) / 330.0, -1.0, 1.0)


func _pan(voice: AudioStreamPlayer2D, side: float) -> void:
	var view: Viewport = get_viewport()
	var point: Vector2 = view.get_visible_rect().size * Vector2(0.5 + 0.36 * side, 0.5)
	voice.global_position = view.get_canvas_transform().affine_inverse() * point


func _play(lane: Lane, sound: AudioStream, gain: float, pitch: float, side: float = 0.0) -> void:
	if AudioServer.get_bus_index(SFX_BUS) < 0:
		return
	var voice: AudioStreamPlayer2D = _voices[lane]
	voice.stream = sound
	voice.volume_db = gain
	voice.pitch_scale = pitch
	_pan(voice, side)
	voice.play()


static func _pattern(notes: String) -> AudioStreamWAV:
	var silence: PackedByteArray = PackedByteArray()
	silence.resize(STEP_FRAMES * 2)
	silence.fill(0)
	var drum: PackedByteArray = _tone(Tone.DRUM).data
	var rim: PackedByteArray = _tone(Tone.RIM).data
	var data: PackedByteArray = PackedByteArray()
	for step: int in notes.length():
		if data.size() > step * STEP_FRAMES * 2:
			continue
		match notes[step]:
			"D": data.append_array(drum)
			"r": data.append_array(rim)
			_: data.append_array(silence)
	var loop: AudioStreamWAV = _wav(data)
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = notes.length() * STEP_FRAMES
	return loop


static func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var sound: AudioStreamWAV = AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.data = data
	return sound


static func _tone(kind: Tone) -> AudioStreamWAV:
	if _tones.has(kind):
		return _tones[kind]
	var count: int = FRAMES[kind]
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var noise: RandomNumberGenerator = RandomNumberGenerator.new()
	noise.seed = 7103 + kind
	var bass: float = 0.0
	var air: float = 0.0
	for frame: int in count:
		var time: float = float(frame) / RATE
		var phase: float = TAU * time
		var sample: float = 0.0
		match kind:
			Tone.DRUM, Tone.RIM:
				var deep: bool = kind == Tone.DRUM
				var head: float = phase * (73.42 if deep else 137.0) + 5.3 * (1.0 - exp(-47.0 * time))
				sample = (0.54 * sin(head) + 0.22 * sin(head * 1.59)) * exp((-8.3 if deep else -23.0) * time)
				sample += noise.randf_range(-0.25, 0.25) * exp(-125.0 * time)
			Tone.WOOD:
				sample = 0.55 * sin(phase * 535.0) * exp(-44.0 * time)
				sample += (0.3 * sin(phase * 1381.0) + 0.15 * sin(phase * 2420.0)) * exp(-88.0 * time)
			Tone.QIN:
				var string_phase: float = phase * 146.83 + 0.22 * (1.0 - exp(-33.0 * time))
				sample = 0.46 * sin(string_phase) * exp(-4.3 * time)
				sample += 0.28 * sin(string_phase * 2.003) * exp(-6.9 * time)
				sample += (0.18 * sin(string_phase * 3.01) + 0.1 * sin(string_phase * 5.06)) * exp(-14.0 * time)
				sample += noise.randf_range(-0.15, 0.15) * exp(-155.0 * time)
			Tone.BRONZE:
				sample = (0.36 * sin(phase * 587.33) + 0.21 * sin(phase * 589.8)) * exp(-4.4 * time)
				sample += (0.21 * sin(phase * 1542.2) + 0.11 * sin(phase * 2320.0)) * exp(-9.7 * time)
			Tone.THUNDER:
				var white: float = noise.randf_range(-1.0, 1.0)
				bass += 0.046 * (white - bass)
				air += 0.38 * (white - air)
				var roll: float = exp(-3.1 * time) * (1.0 + 0.37 * sin(phase * 5.4))
				sample = (1.52 * bass + 0.25 * sin(phase * 49.0 + 4.0 * sin(phase * 3.1))) * roll
				sample += 0.48 * (air - bass) * exp(-10.5 * time) + 0.38 * white * exp(-82.0 * time)
				sample = 0.92 * tanh(sample)
		var envelope: float = minf(1.0, frame / 24.0) * minf(1.0, (count - frame - 1) / 160.0)
		data.encode_s16(frame * 2, roundi(clampf(sample * envelope, -0.97, 0.97) * 32767.0))
	_tones[kind] = _wav(data)
	return _tones[kind]
