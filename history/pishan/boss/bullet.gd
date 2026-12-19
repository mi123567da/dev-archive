extends Area2D

const W02_LAYER := preload("res://animation/weapon_bow/layer_player.gd")
const W02_IMPACT := preload("res://animation/weapon_bow/impact_layer.gd")
const W02_WUP := 72.0 / 410.0
var _w02_arrow: Node2D
var _w02_available := false
var _w02_owner: Node2D
var _w02_impact_spawned := false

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
    _w02_arrow = W02_LAYER.new()
    add_child(_w02_arrow)
    _w02_available = _w02_arrow.configure("res://assets/weapon_bow/runtime.json")
    if _w02_available:
        _w02_arrow.play("arrow_flight")
        _update_w02_visual()
    queue_redraw()

func _physics_process(delta: float) -> void:
    position.x += direction * SPEED * delta
    remaining -= delta
    if remaining <= 0.0:
        queue_free()
    if _w02_available:
        _update_w02_visual()
        if not is_instance_valid(_w02_owner) or not bool(_w02_owner.get("controls_frozen")):
            _w02_arrow.advance(delta)

func _draw() -> void:
    if _w02_available:
        return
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
    _spawn_w02_impact()
    if body.has_method("hit"):
        body.hit()
    queue_free()

func set_visual_owner(player: Node2D) -> void:
    _w02_owner = player
    _update_w02_visual()

func _update_w02_visual() -> void:
    if not _w02_available:
        return
    _w02_arrow.scale = Vector2(-float(direction) * W02_WUP, W02_WUP)
    var summit := 1.0 - smoothstep(-1650.0, -1150.0, global_position.y)
    var underworld := smoothstep(750.0, 1150.0, global_position.y)
    var foothill := maxf(0.0, 1.0 - summit - underworld)
    _w02_arrow.modulate = Color.WHITE * foothill + Color(0.78,0.94,1.0) * summit + Color(0.95,0.8,1.0) * underworld

func _spawn_w02_impact() -> void:
    if _w02_impact_spawned or not _w02_available:
        return
    _w02_impact_spawned = true
    var effect := W02_IMPACT.new()
    effect.name = "W02ArrowImpact"
    effect.direction = direction
    effect.frozen_owner = _w02_owner
    get_parent().add_child(effect)
    effect.global_position = global_position
