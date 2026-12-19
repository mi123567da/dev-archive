extends "res://animation/weapon_bow/layer_player.gd"
## Non-colliding sibling survives projectile queue_free; scene pause is inherited.
const WUP := 72.0 / 410.0
var direction := 1
var frozen_owner: Node2D

func _ready() -> void:
	add_to_group("w02_arrow_impact")
	if not configure("res://assets/weapon_bow/runtime.json") or not play("arrow_impact"):
		queue_free()
		return
	scale = Vector2(-float(direction) * WUP, WUP)

func _physics_process(delta: float) -> void:
	if is_instance_valid(frozen_owner) and bool(frozen_owner.get("controls_frozen")):
		return
	advance(delta)
	if is_finished():
		queue_free()
