extends "res://player.gd"
## Demo-only composition: same base physics, new visual child.
const ACTOR_V2 := preload("res://character/visual_v2/hero_actor_v2.gd")

func _ready() -> void:
	super._ready()
	hero_rig.free()
	hero_rig = ACTOR_V2.new()
	hero_rig.name = "HeroActorV2"
	visual.add_child(hero_rig)
