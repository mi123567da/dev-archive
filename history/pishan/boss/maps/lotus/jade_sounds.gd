extends Node
const AUDIO := preload("res://audio_v2/audio_service.gd")
const HILLS := preload("res://assets/audio_v2/foothill_theme.ogg")
const EAST := preload("res://assets/audio_v2/east_peak_theme.ogg")
const ABYSS := preload("res://assets/audio_v2/youming_music.wav")
const FIRE := preload("res://assets/audio_v2/west_forge/fire.wav")
const THEME := {"jade":[HILLS,1.0,-14.0], "dawn":[EAST,1.0,-13.0], "kiln":[FIRE,0.93,-15.0], "abyss":[ABYSS,1.0,-15.0], "heaven":[EAST,0.84,-12.0]}
const JUMP := preload("res://assets/audio_v2/jump.wav")
const LANTERN := preload("res://assets/audio_v2/east_lantern_lit.ogg")
const DASH := preload("res://assets/audio_v2/dash_whiff.wav")
const SWORD := preload("res://assets/audio_v2/sword_hit_2.wav")
const EVENTS := {
	"pull":[preload("res://assets/audio_v2/bow.wav"),1.1,-9.0],
	"cast":[DASH,1.48,-16.0],"dash":[DASH,1.0,-9.0],
	"jump":[JUMP,1.15,-13.0],"spring":[JUMP,1.56,-8.0],
	"sword":[SWORD,1.18,-14.0],"hit":[preload("res://assets/audio_v2/sword_hit_3.wav"),0.91,-7.0],
	"break":[preload("res://assets/audio_v2/axe_hit.wav"),0.85,-5.0],
	"axe":[DASH,0.67,-11.0], "seed":[LANTERN,1.27,-6.0],
	"shift":[preload("res://assets/audio_v2/teleport.wav"),1.14,-14.0],
	"hurt":[preload("res://assets/audio_v2/hurt.wav"),1.05,-10.0],
	"land":[preload("res://assets/audio_v2/land.wav"),1.1,-16.0]}
var _voices: Array[AudioStreamPlayer] = []
var _beds: Array[AudioStreamPlayer] = []
var _now := 0
var _voice := 0
var _region := ""
var _paused := false

func _ready() -> void:
	for i in 6:
		var track := AudioStreamPlayer.new()
		track.bus = AUDIO.BUS_MUSIC if i < 2 else AUDIO.BUS_SFX
		add_child(track)
		if i < 2:
			_beds.append(track)
			track.finished.connect(track.play)
		else:
			_voices.append(track)

func region(art: String) -> void:
	if art == _region: return
	_region = art
	_now = 1 - _now
	var next: AudioStreamPlayer = _beds[_now]
	next.stream = THEME[art][0]
	next.pitch_scale = THEME[art][1]
	next.volume_db = -60.0
	next.play()
	set_process(true)

func _process(delta: float) -> void:
	if _paused or _region.is_empty(): return
	var active: AudioStreamPlayer = _beds[_now]
	var old: AudioStreamPlayer = _beds[1-_now]
	var level: float = THEME[_region][2]
	active.volume_db = move_toward(active.volume_db,level,delta*45.0)
	if old.playing:
		old.volume_db = move_toward(old.volume_db,-60.0,delta*54.0)
		if old.volume_db <= -59.9: old.stop()
	elif is_equal_approx(active.volume_db,level): set_process(false)

func cue(event: String) -> void:
	if _paused or not EVENTS.has(event): return
	var params: Array = EVENTS[event]
	var voice := _voices[_voice]
	_voice = (_voice+1)%_voices.size()
	voice.stream = params[0]
	voice.pitch_scale = params[1]
	voice.volume_db = params[2]
	voice.play()

func set_paused(value: bool) -> void:
	_paused = value
	for voice in _voices: voice.stream_paused = value
	for track in _beds: track.stream_paused = value
