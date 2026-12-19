extends RefCounted
## One source for the stove aperture, the rim on each figure and the well reflection.
const SOURCE := Vector2(987,470)
const COLD := 0.16
const FORGING := 1.0

static func intensity(stage: String) -> float:
	match stage:
		"core_taken": return COLD
		"forging": return FORGING
		"axe_forged","completed": return 0.35
		_: return 0.56

static func hero_light(foot: Vector2, model_scale: float, heat: float) -> Vector2:
	var ray := SOURCE - (foot - Vector2(0,39))
	var strength := heat * (1.0 - smoothstep(28,292,ray.length()))
	# The rig flips independently of motion. Convert world light into local UV.
	return Vector2(clampf(ray.x/24,-1,1) * signf(model_scale),strength)

static func update_hero(player: CharacterBody2D, heat: float) -> void:
	var material = player.hero_rig.sprite.material
	if material is ShaderMaterial:
		material.set_shader_parameter("hearth",hero_light(player.position,player.visual.scale.x,heat))
