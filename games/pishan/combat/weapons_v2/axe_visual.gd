extends Node2D
## Carry layer only. The ink12 attack frames already contain the complete axe.

# Pixel coordinates in the visible 512 x 512 painting, before its foot offset.
# The forward fist is clear of the torso at rest. In motion the loose hands
# change sides or open, so attach the haft across the back at the sash instead.
const ANCHORS := {
	"sprint": [Vector2(256,213), Vector2(256,213), Vector2(256,213), Vector2(256,213), Vector2(256,233), Vector2(256,233), Vector2(256,228), Vector2(256,228), Vector2(256,213), Vector2(256,213), Vector2(256,213), Vector2(256,213), Vector2(256,233), Vector2(256,233), Vector2(256,228), Vector2(256,228)],
	"rest": [Vector2(216, 249), Vector2(207, 247), Vector2(209, 245), Vector2(214, 250)],
	"run": [
		Vector2(260, 221), Vector2(258, 220), Vector2(247, 215),
		Vector2(249, 220), Vector2(260, 224), Vector2(246, 219),
	],
	"flight": [
		Vector2(245, 275), Vector2(242, 222), Vector2(220, 192),
		Vector2(241, 212), Vector2(240, 225), Vector2(246, 233),
		Vector2(255, 240), Vector2(248, 272), Vector2(260, 284),
	],
}
# Reuse the unobstructed head of the raised axe, including the socket.
const AXE := preload("res://assets/hero_actions_v2/ink12/axe_1.png")
const HEAD_RECT := Rect2(241, 68, 83, 70)
const SOCKET := Vector2(299, 119)
const SOURCE_AXIS := Vector2(139, -72)
const REACH := 154.0
const OVERHANG := 44.0
# Sash height in the two-step walk. The rear shoulder remains centered at x=260.
const WALK_SASH := [229,230,230,230,230,230,230,230,229,229,229,229,229,228,228,228,228,228,
	228,228,228,225,225,225,223,223,223,225,225,225,226,227,228]

@onready var combat = get_parent()

func _ready() -> void:
	name = "AxeVisual"
	# The painting occludes the shaft at the fist or behind the torso.
	z_index = -combat.z_index - 1
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()

func grip_segment() -> PackedVector2Array:
	if combat.selected != "axe" or not combat.is_owned("axe") or not is_instance_valid(combat.host):
		return PackedVector2Array()
	# The base player can start a draw before the presentation adapter
	# updates the painting, or while the adapter is not installed.
	var bow = combat.host.get("archery")
	if is_instance_valid(bow) and (bow.drawing or bow.release_time > 0.0):
		return PackedVector2Array()
	var actor = combat.host.hero_rig
	if not is_instance_valid(actor) or not is_instance_valid(actor.ink):
		return PackedVector2Array()
	var ink = actor.ink
	# Opt in only known carry samples. This also covers diagonal bows, release,
	# hidden rigs, tether, and missing art without using the old portrait hands.
	if not ink.is_visible_in_tree() or ink.drawing or ink.release:
		return PackedVector2Array()
	var walking: bool = ink.painting == "stride"
	var points: Array = WALK_SASH if walking else ANCHORS.get(ink.painting, [])
	if ink.sample < 0 or ink.sample >= points.size():
		return PackedVector2Array()
	var anchor: Vector2 = ink.offset + (Vector2(260,points[ink.sample]) if walking else points[ink.sample])
	var axis := Vector2(-0.67, 0.74) if ink.painting == "rest" else Vector2(0.87, -0.49)
	axis = axis.normalized()
	# Ink is a child of the old sprite. Include its counter-offset, run lift,
	# scale and facing reflection in one transform.
	var pose: Transform2D = global_transform.affine_inverse() * ink.global_transform
	return PackedVector2Array([pose * (anchor - axis * OVERHANG), pose * anchor, pose * (anchor + axis * REACH)])

func main_grip_global() -> Vector2:
	var shaft := grip_segment()
	return to_global(shaft[1]) if not shaft.is_empty() else Vector2.INF

func _draw() -> void:
	var shaft := grip_segment()
	if shaft.is_empty():
		return
	var along := (shaft[2] - shaft[1]) / REACH
	var ink: Sprite2D = combat.host.hero_rig.ink
	var across := -along.orthogonal() * signf(ink.global_transform.determinant() * global_transform.determinant())
	var basis := Transform2D(along, across, shaft[1])
	draw_set_transform_matrix(basis)
	var butt := Vector2(-OVERHANG, 0)
	var end := Vector2(REACH, 0)
	draw_line(butt, end, Color("291a1c"), 16.0, true)
	draw_line(butt, end, Color("623d32"), 11.0, true)
	draw_line(butt + Vector2(0, -3), end + Vector2(0, -3), Color("a97654"), 2.5, true)
	draw_line(butt, butt + Vector2(7, 0), Color("43262a"), 14.0)
	for x in range(-22, 23, 6):
		draw_line(Vector2(x - 2, -6), Vector2(x + 2, 6), Color("47272a"), 4.0)
	var head := Transform2D(-SOURCE_AXIS.angle(), end)
	draw_set_transform_matrix(basis * head)
	draw_texture_rect_region(AXE, Rect2(HEAD_RECT.position - SOCKET, HEAD_RECT.size), HEAD_RECT)
