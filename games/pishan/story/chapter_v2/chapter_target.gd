extends StaticBody2D
signal struck
var active := true

func _ready() -> void:
	collision_layer = 2
	collision_mask = 0

func hit() -> void:
	if active:
		active = false
		struck.emit()
