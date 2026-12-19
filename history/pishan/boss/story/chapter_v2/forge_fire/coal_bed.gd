extends Node2D

const COALS := preload("res://story/chapter_v2/forge_fire/coal.png")
const MOUTH := Rect2(949, 452, 76, 31)
const EMBER := Vector2(974, 468)
const BURST := 0.24
const VELOCITIES := [Vector2(-102,-112), Vector2(-62,-155), Vector2(-21,-105), Vector2(35,-164), Vector2(76,-118), Vector2(114,-73)]

@onready var chapter := get_parent()
var burn_time := 0.0
var burst_left := 0.0
var last_strike := -1.0
var last_cooldown := 0.0

func _process(delta: float) -> void:
	if not chapter.started or chapter.local_paused or chapter.controls.settings_open:
		return
	burn_time = fmod(burn_time + delta, 0.8)
	burst_left = maxf(0.0, burst_left - delta)
	# The timing marker records early and late swings too. Cooldown covers
	# successive valid swings landed at the very same meter position.
	if chapter.meter.last_strike != last_strike or chapter.hammer_cooldown > last_cooldown:
		burst_left = BURST
	last_strike = chapter.meter.last_strike
	last_cooldown = chapter.hammer_cooldown
	queue_redraw()

func _draw() -> void:
	var frame := mini(3, floori(burn_time * 5.0))
	draw_texture_rect_region(COALS, MOUTH, Rect2(frame * 160, 0, 160, 76))
	if burst_left <= 0:
		return
	var age := BURST - burst_left
	var tint := Color(1.0, 0.72, 0.32, sqrt(burst_left / BURST))
	for velocity: Vector2 in VELOCITIES:
		var tip := EMBER + velocity * age + Vector2.DOWN * 185.0 * age * age
		draw_line(tip - velocity * 0.032, tip, tint, 1.8, true)
