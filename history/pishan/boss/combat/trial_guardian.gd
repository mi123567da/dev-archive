extends StaticBody2D

signal destroyed

@export var health := 5
var sprite: Node2D
var _pulse := 0.0
var _hit_flash := 0.0

func _ready() -> void:
	add_to_group("trial_guardian")
	collision_layer = 2
	collision_mask = 0
	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 32.0
	collision.shape = shape
	add_child(collision)
	sprite = preload("res://combat/trial_orb.gd").new()
	add_child(sprite)

func _process(delta: float) -> void:
	_pulse += delta
	_hit_flash = maxf(0.0, _hit_flash-delta)
	if is_instance_valid(sprite):
		sprite.modulate = Color("fff2c3") if _hit_flash > 0.0 else Color(1.0, 0.76 + 0.18 * sin(_pulse * 4.0), 0.68 + 0.18 * sin(_pulse * 4.0), 1.0)

func hit(amount: int = 1) -> void:
	if health <= 0:
		return
	health -= maxi(1, amount)
	_hit_flash = 0.14
	sprite.modulate = Color("fff2c3")
	if health <= 0:
		var debris = preload("res://combat/orb_exit.gd").new()
		debris.position=position
		debris.sword=(get_parent().get("sword_room")==true)
		get_parent().call_deferred("add_child",debris)
		destroyed.emit()
		visible = false
		for child in get_children():
			if child is CollisionShape2D:
				child.set_deferred("disabled", true)

func reset_trial() -> void:
	health = 5
	_hit_flash = 0.0
	visible = true
	for child in get_children():
		if child is CollisionShape2D:
			child.set_deferred("disabled", false)
