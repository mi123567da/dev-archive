extends Node2D

const BAMBOO := preload("bamboo.png")
const FERN := preload("fern.png")
const LITTER := preload("litter.png")
const TWIG := preload("twig.png")

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# Base positions are relative to the courtyard spawn, in world units.
	_plant(BAMBOO, Vector2(504, -51), 165, -1, Color(0.65, 0.74, 0.84))
	_plant(FERN, Vector2(-506, 77), 186, 6, Color(0.74, 0.83, 0.77))
	_plant(LITTER, Vector2(-430, 65), 92, 6, Color(0.84, 0.78, 0.71))
	var twig := _plant(TWIG, Vector2(450, -51), 116, -1, Color(0.77, 0.83, 0.87))
	twig.offset.x = 0
	var wind := create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	twig.rotation = -0.018
	wind.tween_property(twig, "rotation", 0.018, 2.4)
	wind.tween_property(twig, "rotation", -0.018, 2.4)

func _plant(art: Texture2D, base: Vector2, width: float, depth: int, tint: Color) -> Sprite2D:
	var plant := Sprite2D.new()
	plant.name = art.resource_path.get_file().get_basename()
	plant.texture = art
	plant.centered = false
	plant.offset = Vector2(-art.get_width() * 0.5, -art.get_height())
	plant.scale = Vector2.ONE * width / art.get_width()
	plant.position = base
	plant.z_index = depth
	plant.modulate = tint
	add_child(plant)
	return plant
