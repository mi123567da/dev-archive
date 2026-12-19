extends StaticBody2D

signal destroyed
var health := 3
var sprite: Sprite2D

func _ready() -> void:
    collision_layer = 2
    collision_mask = 0
    var collision := CollisionShape2D.new()
    var shape := CircleShape2D.new()
    shape.radius = 30.0
    collision.shape = shape
    add_child(collision)
    sprite = Sprite2D.new()
    sprite.texture = load("res://assets/target.svg")
    add_child(sprite)

func hit(amount: int = 1) -> void:
    health -= maxi(1, amount)
    sprite.modulate = Color("ffe1a1") if health == 1 else Color("ffb3a6")
    if health <= 0:
        destroyed.emit()
        queue_free()
