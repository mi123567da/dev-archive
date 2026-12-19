extends Node2D
## Drawn in world units, independently of the current body or weapon artwork.
const LIFT_SECONDS := 0.17
const CONTACT_SECONDS := 0.21

var lift_left := 0.0
var contact_left := 0.0
var _lift_origin := Vector2.ZERO
var _contact_origin := Vector2.ZERO
var _contact_strength := 0.0

func advance(delta: float, jumped: bool, impact_speed: float) -> void:
	var needs_redraw := lift_left > 0.0 or contact_left > 0.0
	lift_left = maxf(0.0, lift_left - delta)
	contact_left = maxf(0.0, contact_left - delta)
	if jumped:
		lift_left = LIFT_SECONDS
		_lift_origin = global_position
		needs_redraw = true
	if impact_speed >= 100.0:
		contact_left = CONTACT_SECONDS
		_contact_origin = global_position
		_contact_strength = remap(clampf(impact_speed, 100.0, 650.0), 100.0, 650.0, 0.58, 1.0)
		needs_redraw = true
	if needs_redraw:
		queue_redraw()

func clear() -> void:
	if lift_left > 0.0 or contact_left > 0.0:
		lift_left = 0.0
		contact_left = 0.0
		queue_redraw()

func _draw() -> void:
	if lift_left > 0.0:
		var fade := lift_left / LIFT_SECONDS
		var foot := to_local(_lift_origin)
		for side in [-1.0, 1.0]:
			var tip := foot + Vector2(side * (11.0 + 8.0 * (1.0 - fade)), -5.0 + 8.0 * (1.0 - fade))
			draw_line(tip - Vector2(side * 2.0, 11.0), tip, Color(0.69, 0.83, 0.91, 0.53 * fade), 1.5, true)
	if contact_left > 0.0:
		var fade := contact_left / CONTACT_SECONDS
		var foot := to_local(_contact_origin)
		var spread := (1.0 - fade) * 19.0 * _contact_strength
		for side in [-1.0, 1.0]:
			var inner := foot + Vector2(side * (7.0 + spread), -2.0)
			var outer := inner + Vector2(side * (12.0 + spread * 0.4), -4.0)
			draw_line(inner, outer, Color(0.76, 0.81, 0.86, fade * 0.67 * _contact_strength), 2.4, true)
			draw_circle(outer + Vector2(side * 4.0, -4.0), 1.6, Color(0.78, 0.86, 0.91, fade * 0.48), true, -1.0, true)
