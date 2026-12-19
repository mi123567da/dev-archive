extends Node

const THEME_PATH = "res://assets/theme.ogg"
const SAMPLE_RATE = 24000
const ACTION_VOICES = 6
const RESULT_VOICES = 2
const MUSIC_DB = -19.0
const EFFECT_DB = -20.0

var _music: AudioStreamPlayer
var _fade: Tween
var _resume_at: float = 0.0
var _muted: bool = false
var _voices: Array[AudioStreamPlayer] = []
var _clips: Dictionary = {}
var _last_played: Dictionary = {}
var _random: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_generate_clips()
	for index in range(ACTION_VOICES + RESULT_VOICES):
		var voice = AudioStreamPlayer.new()
		voice.volume_db = EFFECT_DB
		add_child(voice)
		_voices.append(voice)

	if not ResourceLoader.exists(THEME_PATH):
		return
	var theme: AudioStreamOggVorbis = load(THEME_PATH) as AudioStreamOggVorbis
	if theme == null:
		return
	var looped: AudioStreamOggVorbis = theme.duplicate() as AudioStreamOggVorbis
	looped.loop = true
	_music = AudioStreamPlayer.new()
	_music.stream = looped
	add_child(_music)
	if not _muted:
		_start_music()


func play(cue: String) -> void:
	if _muted or not is_inside_tree() or not _clips.has(cue):
		return
	var result: bool = cue in ["win", "end", "fail"]
	var now: int = Time.get_ticks_msec()
	var last: int = _last_played.get(cue, -1000)
	var gap: int = 300 if result else 42
	if now - last < gap:
		return
	var first: int = ACTION_VOICES if result else 0
	var limit: int = _voices.size() if result else ACTION_VOICES
	for index in range(first, limit):
		var voice: AudioStreamPlayer = _voices[index]
		if not voice.playing:
			voice.stream = _clips[cue]
			voice.play()
			_last_played[cue] = now
			return


func set_muted(value: bool) -> void:
	if _muted == value:
		return
	_muted = value
	if _muted:
		_stop_all()
	elif _music != null and is_inside_tree():
		_start_music()


func _start_music() -> void:
	_music.volume_db = -56.0
	_music.play(_resume_at)
	_fade = create_tween()
	_fade.tween_property(_music, "volume_db", MUSIC_DB, 1.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _stop_all() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null
	if _music != null and _music.playing:
		_resume_at = _music.get_playback_position()
		_music.stop()
	for voice in _voices:
		voice.stop()
	_last_played.clear()


func _exit_tree() -> void:
	_stop_all()


func _generate_clips() -> void:
	_random.seed = 0x4D4F4F4E
	var samples: PackedFloat32Array = _buffer(0.18)
	_tone(samples, 0.0, 0.18, 392.0, 0.42, 660.0, 0.025)
	_tone(samples, 0.014, 0.12, 784.0, 0.12, 1175.0, 0.018)
	_store("aim", samples)

	samples = _buffer(0.28)
	_noise(samples, 0.0, 0.28, 2.4, 0.64, 0.045, 0.048)
	_tone(samples, 0.022, 0.21, 285.0, 0.36, 72.0, 0.037)
	_store("dash", samples)

	samples = _buffer(0.26)
	_noise(samples, 0.0, 0.085, 1.65, 0.96, 0.18, 0.001)
	_tone(samples, 0.0, 0.14, 177.0, 0.62, 65.0, 0.002)
	for chip in range(7):
		var onset: float = 0.018 + chip * 0.026 + _random.randf_range(0.0, 0.012)
		var gain: float = 0.54 - chip * 0.06
		var pitch: float = _random.randf_range(730.0, 2700.0)
		_noise(samples, onset, 0.042, gain * 2.0, 0.88, 0.32, 0.001)
		_tone(samples, onset, 0.065, pitch, gain * 0.65, pitch * 0.82, 0.001)
	_store("crack", samples)

	samples = _buffer(0.5)
	_bell(samples, 0.0, 0.32, 880.0, 0.56)
	_bell(samples, 0.066, 0.434, 1318.51, 0.42)
	_store("chime", samples)

	samples = _buffer(0.2)
	_tone(samples, 0.0, 0.16, 196.0, 0.65, 123.0)
	_tone(samples, 0.0, 0.12, 207.65, 0.32, 132.0)
	_tone(samples, 0.065, 0.135, 146.83, 0.48, 98.0)
	_noise(samples, 0.0, 0.06, 0.72, 0.54, 0.1, 0.002)
	_store("deny", samples)

	samples = _buffer(0.36)
	_tone(samples, 0.0, 0.36, 329.63, 0.57, 987.77, 0.018)
	_tone(samples, 0.055, 0.3, 659.26, 0.19, 1480.0, 0.02)
	_noise(samples, 0.0, 0.34, 0.85, 0.14, 0.64, 0.018)
	samples.reverse()
	_store("undo", samples)

	samples = _buffer(1.02)
	_bell(samples, 0.0, 0.45, 440.0, 0.5)
	_bell(samples, 0.085, 0.48, 587.33, 0.5)
	_bell(samples, 0.17, 0.52, 739.99, 0.44)
	_bell(samples, 0.285, 0.735, 880.0, 0.54)
	_tone(samples, 0.285, 0.68, 293.66, 0.38, 293.66, 0.03)
	_store("win", samples)

	samples = _buffer(1.85)
	_tone(samples, 0.0, 1.85, 146.83, 0.43, 146.83, 0.12)
	_tone(samples, 0.12, 1.62, 220.0, 0.32, 220.0, 0.16)
	_bell(samples, 0.0, 0.82, 587.33, 0.48)
	_bell(samples, 0.19, 0.84, 880.0, 0.4)
	_bell(samples, 0.41, 0.9, 739.99, 0.36)
	_bell(samples, 0.68, 1.17, 1174.66, 0.38)
	_bell(samples, 0.68, 1.14, 293.66, 0.44)
	_store("end", samples)

	samples = _buffer(0.068)
	_tone(samples, 0.0, 0.068, 760.0, 0.37, 510.0, 0.002)
	_tone(samples, 0.0, 0.028, 1640.0, 0.14, 1420.0, 0.001)
	_store("tap", samples)

	samples = _buffer(0.63)
	_tone(samples, 0.0, 0.32, 329.63, 0.52, 293.66, 0.018)
	_tone(samples, 0.145, 0.485, 246.94, 0.55, 196.0, 0.025)
	_tone(samples, 0.15, 0.48, 123.47, 0.3, 98.0, 0.04)
	_store("fail", samples)


func _buffer(seconds: float) -> PackedFloat32Array:
	var samples = PackedFloat32Array()
	samples.resize(roundi(seconds * SAMPLE_RATE))
	return samples


func _bell(samples: PackedFloat32Array, start: float, length: float, hz: float, gain: float) -> void:
	_tone(samples, start, length, hz, gain)
	_tone(samples, start, length * 0.57, hz * 2.008, gain * 0.24)
	_tone(samples, start, length * 0.22, hz * 3.94, gain * 0.11)


func _tone(samples: PackedFloat32Array, start: float, length: float, hz: float,
		gain: float, end_hz: float = 0.0, attack: float = 0.004) -> void:
	var offset: int = roundi(start * SAMPLE_RATE)
	var count: int = mini(roundi(length * SAMPLE_RATE), samples.size() - offset)
	var sweep: float = 0.5 * (end_hz - hz) if end_hz > 0.0 else 0.0
	for frame in range(count):
		var time: float = float(frame) / SAMPLE_RATE
		var progress: float = float(frame) / count
		var tail: float = 1.0 - progress
		var wave: float = sin(TAU * time * (hz + sweep * progress))
		samples[offset + frame] += gain * wave * smoothstep(0.0, attack, time) * tail * tail


func _noise(samples: PackedFloat32Array, start: float, length: float, gain: float,
		brightness: float, end_brightness: float, attack: float) -> void:
	var offset: int = roundi(start * SAMPLE_RATE)
	var count: int = mini(roundi(length * SAMPLE_RATE), samples.size() - offset)
	var fast: float = 0.0
	var slow: float = 0.0
	for frame in range(count):
		var time: float = float(frame) / SAMPLE_RATE
		var progress: float = float(frame) / count
		var tail: float = 1.0 - progress
		var rate: float = lerpf(brightness, end_brightness, progress)
		fast += rate * (_random.randf_range(-1.0, 1.0) - fast)
		slow += rate * 0.24 * (fast - slow)
		samples[offset + frame] += gain * (fast - slow) * smoothstep(0.0, attack, time) * tail * tail


func _store(cue: String, samples: PackedFloat32Array) -> void:
	var peak: float = 1.0
	for amplitude in samples:
		peak = maxf(peak, absf(amplitude))
	var scale: float = 32760.0 / peak
	var pcm = PackedByteArray()
	pcm.resize(samples.size() * 2)
	for frame in range(samples.size()):
		pcm.encode_s16(frame * 2, roundi(samples[frame] * scale))
	var clip = AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = SAMPLE_RATE
	clip.stereo = false
	clip.data = pcm
	_clips[cue] = clip
