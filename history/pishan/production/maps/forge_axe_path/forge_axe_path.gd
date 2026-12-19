extends Node2D

const ART := preload("res://maps/forge_axe_path/forge_art.gd")
const STATE_KEY := "forge_axe_path_open"
# Reference pixels. The far lip overlaps the solid slope of repair_flight_062.
const START := Vector2(120, 359)
const GATE_FOOT := Vector2(164.5, 340.5)
const END := Vector2(333, 281)

class TrialStone extends StaticBody2D:
	# Arrows and ordinary blade hits use this interface too. Only the weapon
	# controller's confirmed axe impact below can open the path.
	func hit() -> void:
		pass

var map: Node2D
var stone := TrialStone.new()
var beyond: StaticBody2D
var sign: Label
var overview_path := Line2D.new()

func configure(host: Node2D) -> void:
	map = host
	name = "ForgeAxePath"
	map.add_child(self)
	z_index = 3
	var start := START * float(map.map_scale)
	var end := END * float(map.map_scale)
	var foot := GATE_FOOT * float(map.map_scale)
	overview_path.points = PackedVector2Array([start, foot, end])
	overview_path.width = 32
	overview_path.default_color = Color("87d6b1")
	map.overview.add_child(overview_path)
	map.overview.move_child(overview_path, map.overview_route_shadow.get_index())
	add_child(ART.KilnBase.new(map))
	_shelf(start, foot)
	beyond = _shelf(foot, end)
	stone.position = foot - Vector2(0, 38)
	stone.add_to_group("ability_gates")
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(84, 92)
	shape.shape = box
	stone.add_child(shape)
	stone.add_child(ART.Seal.new())
	add_child(stone)
	sign = ART.make_sign(self)
	map.player.weapons_v2.landed.connect(_on_landed)
	restore_campaign()

func _shelf(a: Vector2, b: Vector2) -> StaticBody2D:
	var shelf := StaticBody2D.new()
	shelf.add_to_group("walkable_platforms")
	shelf.set_meta("one_way", true)
	shelf.set_meta("region", "mountain")
	add_child(shelf)
	var polygon := PackedVector2Array([a,b,b+Vector2(0,14),a+Vector2(0,14)])
	var shape := CollisionPolygon2D.new()
	shape.polygon = polygon
	shape.one_way_collision = true
	shelf.add_child(shape)
	shelf.add_child(ART.Stairs.new(a, b, map, a == START * float(map.map_scale)))
	return shelf

func _on_landed(target: Node2D, _units: int) -> void:
	if target != stone or map.player.weapons_v2.selected != "axe" or not map.has_axe or not stone.visible:
		return
	map.world_state[STATE_KEY] = true
	restore_campaign()
	map._say("斧纹裂开了。沿石径向右上方走，通往中峰。")
	map.campaign_changed.emit()

func restore_campaign() -> void:
	var saved: Variant = map.world_state.get(STATE_KEY, false)
	var opened: bool = map.has_axe and saved is bool and saved
	stone.visible = not opened
	stone.collision_layer = 0 if opened else 3
	overview_path.visible = opened
	beyond.visible = opened
	beyond.collision_layer = 1 if opened else 0
	ART.set_sign(sign, stone.position, opened)

func hint_at(point: Vector2) -> String:
	if not stone.visible or point.distance_to(stone.position) > 425.0:
		return ""
	if not map.has_axe:
		return "斧纹封住了近路。下方旧道仍可通行。"
	return "公冶衡：顺着纹走，铁不骗人。面向斧纹按 %s 挥斧。" % map.controls.prompt("axe_attack")
