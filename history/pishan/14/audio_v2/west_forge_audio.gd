extends Node
## Lives with the embedded chapter. The overworld audio service stays paused.
const FIRE := preload("res://assets/audio_v2/west_forge/fire.wav")
const HIT := preload("res://assets/audio_v2/west_forge/hit.wav")
const MISS := preload("res://assets/audio_v2/west_forge/miss.wav")
const FORMED := preload("res://assets/audio_v2/west_forge/formed.wav")
var audio: Node
@onready var chapter := get_parent()
var fire := AudioStreamPlayer.new()
var hammer := AudioStreamPlayer.new()
var last_hits: int
var last_cooldown: float

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Sample the latch before the chapter decrements it in _process.
	process_priority = -1
	last_hits = chapter.state.hammer_hits
	last_cooldown = chapter.hammer_cooldown
	var loop: AudioStreamWAV = FIRE.duplicate()
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = int(round(loop.get_length() * loop.mix_rate))
	fire.stream = loop
	for voice in [fire, hammer]:
		voice.bus = audio.BUS_SFX
		add_child(voice)
	chapter.progress_changed.connect(_on_progress)

func _active() -> bool:
	return is_instance_valid(audio) and not audio._draining and not chapter.is_queued_for_deletion() and chapter.started and not chapter.local_paused and not chapter.controls.settings_open and not get_tree().paused

func _on_progress(snapshot: Dictionary) -> void:
	if snapshot.hammer_hits > last_hits and _active():
		_strike(FORMED if snapshot.stage == "axe_forged" else HIT, -9.0)
		last_cooldown = chapter.hammer_cooldown
	last_hits = snapshot.hammer_hits

func _process(_delta: float) -> void:
	var cooldown: float = chapter.hammer_cooldown
	var active := _active()
	if active and chapter.state.stage == "forging" and cooldown > last_cooldown:
		# A real swing reset the latch without advancing hammer_hits.
		_strike(MISS, -13.0)
	last_cooldown = cooldown
	if not active:
		fire.stop()
		hammer.stop()
		return
	var distance: float = chapter.player.position.distance_to(chapter.anchor("forge"))
	var proximity := clampf(1.0 - distance / 320.0, 0.0, 1.0)
	if proximity <= 0.0:
		fire.stop()
	else:
		fire.volume_db = -21.0 + linear_to_db(proximity)
		if not fire.playing:
			fire.play()

func _strike(stream: AudioStream, gain: float) -> void:
	hammer.stream = stream
	hammer.volume_db = gain
	hammer.play()
