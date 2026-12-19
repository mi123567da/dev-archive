extends RefCounted
## Transient motion between the two poses already represented in chapter saves.
const CAPTIVE := [Vector2(795, 520), Vector2(855, 520), Vector2(910, 520)]
const SAFE := [Vector2(1130, 520), Vector2(1215, 520), Vector2(745, 520)]
const STAGGER := 0.12
const WALK_TIME := 0.95

var elapsed := WALK_TIME + 2 * STAGGER

func begin() -> void:
	elapsed = 0.0

func advance(delta: float) -> void:
	elapsed = minf(elapsed + delta, WALK_TIME + 2 * STAGGER)

func foot_position(index: int, freed: bool) -> Vector2:
	if not freed:
		return CAPTIVE[index]
	var phase := clampf((elapsed - index * STAGGER) / WALK_TIME, 0.0, 1.0)
	if phase >= 1.0:
		return SAFE[index]
	var start: Vector2 = CAPTIVE[index]
	var point := start.lerp(SAFE[index], smoothstep(0.0, 1.0, phase))
	point.y -= absf(sin(phase * PI * 5.0)) * 3.0
	return point
