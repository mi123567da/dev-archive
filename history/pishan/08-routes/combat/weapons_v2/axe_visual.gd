extends Node2D
## Axe-only attachment. Add as a child of AxeCombat after its setup sets z_index.

const HEAD_DISTANCE := 30.0
const HANDLE_OVERHANG := 3.5
const SHAFT_COLOR := Color("9a7955")
const BLADE_COLOR := Color("ffbe69")
# Surface materials cut from the 02 equipment atlas; geometry below is unchanged.
const WOOD_TEX := preload("res://assets/weapon_materials/pine_varnish.png")
const ROPE_TEX := preload("res://assets/weapon_materials/hemp_rope.png")
const IRON_TEX := preload("res://assets/weapon_materials/blue_iron.png")
const BRASS_TEX := preload("res://assets/weapon_materials/brass.png")
const SHAFT_WIDTH := 2.5

# Fist centers measured on the left-facing portrait for this attachment.
const SWING_GRIPS := [
	[Vector2(179, 191), Vector2(268, 222)],
	[Vector2(126, 370), Vector2(149, 382)],
	[Vector2(146, 463), Vector2(206, 475)],
	[Vector2(277, 260), Vector2(298, 285)],
]
# Portrait-space centers of the camera-side palm, including landing recovery.
const JUMP_GRIPS := {
	7: Vector2(275, 212), 8: Vector2(409, 186), 9: Vector2(282, 192),
	10: Vector2(244, 237), 11: Vector2(267, 278), 12: Vector2(193, 345),
	13: Vector2(240, 323), 14: Vector2(229, 308), 15: Vector2(223, 314),
}
const IDLE_GRIPS := [
	Vector2(263, 295), Vector2(263, 295), Vector2(266, 295), Vector2(266, 294),
	Vector2(264, 295), Vector2(264, 293), Vector2(266, 292), Vector2(263, 292),
	Vector2(264, 292), Vector2(263, 297), Vector2(267, 305), Vector2(262, 296),
	Vector2(264, 296), Vector2(265, 295), Vector2(264, 298), Vector2(264, 296),
]

@onready var combat = get_parent()

func _ready() -> void:
	name = "AxeVisual"
	# The portrait itself masks the handle where the opaque fists cover it.
	z_index = -combat.z_index - 1
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()

func main_grip_global() -> Vector2:
	var actor = combat.host.hero_rig
	var pose: AnimatedSprite2D = actor.sprite
	if pose.animation == &"axe":
		return pose.to_global(SWING_GRIPS[pose.frame][0])
	if actor.uses_video_pose():
		return actor.hand_socket_global()
	if pose.animation == &"jump" and JUMP_GRIPS.has(pose.frame):
		return pose.to_global(JUMP_GRIPS[pose.frame])
	if pose.animation == &"idle":
		return pose.to_global(IDLE_GRIPS[pose.frame])
	return actor.hand_socket_global()

func grip_segment() -> PackedVector2Array:
	if combat.selected != "axe" or not combat.is_owned("axe"):
		return PackedVector2Array()
	var actor = combat.host.hero_rig
	if not is_instance_valid(actor) or not actor.is_visible_in_tree():
		return PackedVector2Array()
	var pose: AnimatedSprite2D = actor.sprite
	var grip := to_local(main_grip_global())
	var tail_distance := HANDLE_OVERHANG
	var axis: Vector2
	if pose.animation == &"axe":
		var off_grip := to_local(pose.to_global(SWING_GRIPS[pose.frame][1]))
		var span := grip - off_grip
		axis = span.normalized()
		tail_distance += span.length()
	else:
		# Only the axe clip has a two-handed grip. In locomotion, let the
		# weapon clear the other arm and follow the one hand through the turn.
		var resting_grip := pose.animation == &"idle" or (pose.animation == &"jump" and JUMP_GRIPS.has(pose.frame))
		# The portrait faces left in texture space, so the mirrored rig flips it.
		# Resting the axe in front of the body keeps the head clear of the torso.
		var facing := -signf(pose.global_transform.get_scale().x)
		var authored_axis := Vector2(facing * 0.72, -0.69) if resting_grip else Vector2(-facing * 0.85, -0.52)
		if combat.phase != "idle" and pose.animation != &"idle":
			var spec: Dictionary = combat.SPECS["axe"]
			var sweep := clampf((combat._elapsed - float(spec.windup)) / float(spec.active), 0.0, 1.0)
			var angle := lerpf(-1.3, 1.05, sweep)
			authored_axis = Vector2(-cos(angle), sin(angle))
		axis = authored_axis.normalized()
	return PackedVector2Array([grip - axis * tail_distance, grip, grip + axis * HEAD_DISTANCE])

func _draw() -> void:
	var shaft := grip_segment()
	if shaft.is_empty():
		return
	var tip := shaft[2]
	var axis := (tip - shaft[1]).normalized()
	# Reflect the blade silhouette with the body, not with the locked hit direction.
	var pose: AnimatedSprite2D = combat.host.hero_rig.sprite
	var blade := axis.orthogonal() * signf(pose.global_transform.determinant())
	var shaft_end := tip + axis * 3.0
	# Same footprint as the former 2.5-wide line: varnished pine, grain along the haft.
	_strip(shaft[0], shaft_end, blade, SHAFT_WIDTH, WOOD_TEX, 0.0, shaft[0].distance_to(shaft_end) / 22.0, 0.1, 0.9)
	# Hemp wrap around the main grip and a brass collar under the head, both inside the haft outline.
	var grip := shaft[1]
	_strip(grip - axis * 4.0, grip + axis * 4.0, blade, SHAFT_WIDTH, ROPE_TEX, 0.0, 0.6, 0.0, 1.0)
	_strip(tip - axis * 4.0, tip - axis * 1.0, blade, SHAFT_WIDTH, BRASS_TEX, 0.0, 0.25, 0.1, 0.5)
	# Blade keeps its five vertices; blue-grey iron, hammered near the haft, polished toward the edge.
	var head := PackedVector2Array([tip - blade * 6.0, tip + axis * 4.0 - blade * 5.0,
		tip + axis * 8.0 + blade * 6.0, tip - axis * 5.0 + blade * 8.0, tip - axis * 3.0])
	var uvs := PackedVector2Array()
	for p in head:
		var d := p - tip
		uvs.append(Vector2(d.dot(axis) / 26.0 + 0.5, clampf((d.dot(blade) + 6.0) / 14.0, 0.02, 0.98)))
	draw_polygon(head, PackedColorArray([Color.WHITE]), uvs, IRON_TEX)

func _strip(from: Vector2, to: Vector2, side: Vector2, width: float, tex: Texture2D,
		u0: float, u1: float, v0: float, v1: float) -> void:
	var h := side * (width * 0.5)
	draw_polygon(PackedVector2Array([from - h, to - h, to + h, from + h]), PackedColorArray([Color.WHITE]),
		PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]), tex)
