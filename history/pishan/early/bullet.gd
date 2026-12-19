extends Area2D

const SPEED := 650.0
const LIFETIME := 1.7
var direction := 1
var remaining := LIFETIME

func _ready() -> void:
    add_to_group("bullet")
    var collision := CollisionShape2D.new()
    var shape := CircleShape2D.new()
    shape.radius = 8.0
    collision.shape = shape
    add_child(collision)
    body_entered.connect(_on_body_entered)
    queue_redraw()

func _physics_process(delta: float) -> void:
    position.x += direction * SPEED * delta
    remaining -= delta
    if remaining <= 0.0:
        queue_free()

func _draw() -> void:
    var tip := Vector2(float(direction) * 10.0, 0.0)
    var tail := Vector2(float(-direction) * 22.0, 0.0)
    var summit := 1.0 - smoothstep(-1650.0, -1150.0, global_position.y)
    var underworld := smoothstep(750.0, 1150.0, global_position.y)
    var foothill := maxf(0.0, 1.0 - summit - underworld)
    var shaft := Color("8b7250") * foothill + Color("526982") * summit + Color("674577") * underworld
    var glint := Color("edcf8d") * foothill + Color("bce5f5") * summit + Color("e1b7ff") * underworld
    var point_color := Color("e7dfc7") * foothill + Color("e0f5ff") * summit + Color("f1d7ff") * underworld
    var wake := Color("72a79b") * foothill + Color("80c7ed") * summit + Color("bd69ef") * underworld
    draw_line(tail, tip, shaft, 3.0, true)
    draw_line(tail + Vector2(0, -1), tip + Vector2(0, -1), glint, 1.0, true)
    draw_colored_polygon(PackedVector2Array([tip + Vector2(float(direction) * 9, 0), tip + Vector2(float(-direction) * 3, -5), tip + Vector2(float(-direction) * 3, 5)]), point_color)
    for offset in [-4.0, 4.0]:
        draw_line(tail + Vector2(float(direction) * 3, 0), tail + Vector2(float(-direction) * 7, offset), wake, 2.0, true)

func _on_body_entered(body: Node2D) -> void:
    if body.has_method("hit"):
        body.hit()
    queue_free()
