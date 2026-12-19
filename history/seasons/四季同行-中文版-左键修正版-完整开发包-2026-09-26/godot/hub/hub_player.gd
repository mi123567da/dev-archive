extends CharacterBody2D

const MOVE_SPEED := 235.0

var _avatar: Sprite2D
var movement_enabled := true
var movement_bounds := Rect2(200.0, 200.0, 880.0, 392.0)


func configure_avatar(gender: String, woman_texture: Texture2D, man_texture: Texture2D) -> void:
	if _avatar == null:
		_avatar = Sprite2D.new()
		_avatar.name = "ApprovedAvatarPlaceholder"
		_avatar.scale = Vector2(0.105, 0.105)
		_avatar.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(_avatar)
	_avatar.texture = woman_texture if gender == "woman" else man_texture


func _physics_process(_delta: float) -> void:
	if not movement_enabled:
		velocity = Vector2.ZERO
		move_and_slide()
		return
	var direction := Input.get_vector("hub_left", "hub_right", "hub_up", "hub_down")
	velocity = direction * MOVE_SPEED
	move_and_slide()
	position = Vector2(
		clampf(position.x, movement_bounds.position.x, movement_bounds.end.x),
		clampf(position.y, movement_bounds.position.y, movement_bounds.end.y)
	)
