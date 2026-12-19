extends StaticBody2D

signal destroyed

@export var health := 5
var sprite: Sprite2D
var _pulse := 0.0

func _ready() -> void:
	add_to_group("trial_guardian")
	collision_layer = 2
	collision_mask = 0
	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 32.0
	collision.shape = shape
	add_child(collision)
	sprite = Sprite2D.new()
	sprite.texture = load("res://assets/target.svg")
	add_child(sprite)

func _process(delta: float) -> void:
	_pulse += delta
	if is_instance_valid(sprite):
		sprite.modulate = Color(1.0, 0.76 + 0.18 * sin(_pulse * 4.0), 0.68 + 0.18 * sin(_pulse * 4.0), 1.0)

func hit() -> void:
	if health <= 0:
		return
	health -= 1
	sprite.modulate = Color("fff2c3")
	if health <= 0:
		destroyed.emit()
		visible = false
		for child in get_children():
			if child is CollisionShape2D:
				child.set_deferred("disabled", true)

func reset_trial() -> void:
	health = 5
	visible = true
	for child in get_children():
		if child is CollisionShape2D:
			child.set_deferred("disabled", false)
