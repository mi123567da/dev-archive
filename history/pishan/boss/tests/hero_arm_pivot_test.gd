extends SceneTree

const HERO_RIG_SCENE := preload("res://assets/hero_walk_rig/HeroWalkRig.tscn")
const POSITION_TOLERANCE := 0.05
const ANGLE_TOLERANCE := 0.01
const SHOULDER_TURN := 0.3
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var rig := HERO_RIG_SCENE.instantiate() as Node2D
	root.add_child(rig)
	await process_frame
	var animator := rig.get_node("AnimationPlayer") as AnimationPlayer
	var walk := animator.get_animation(&"walk")
	var waist := rig.get_node("Skeleton2D/Pelvis/Waist") as Bone2D
	var neck := waist.get_node("Neck") as Bone2D
	var left := _arm_nodes(neck, "Left")
	var right := _arm_nodes(neck, "Right")
	var samples: Array[Dictionary] = []
	_check(walk.track_get_key_count(0) == 12, "actual game walk exposes all 12 authored keys")
	for frame in walk.track_get_key_count(0):
		animator.play(&"walk")
		animator.seek(walk.track_get_key_time(0, frame), true)
		animator.pause()
		var torso_down := (waist.global_position - neck.global_position).normalized()
		var torso_side := Vector2(-torso_down.y, torso_down.x)
		var left_sample := _sample_arm(left, neck.global_position, torso_down, torso_side)
		var right_sample := _sample_arm(right, neck.global_position, torso_down, torso_side)
		samples.append({"left": left_sample, "right": right_sample})
		if frame > 0:
			for side in ["left", "right"]:
				var reference: Dictionary = samples[0][side]
				var sample: Dictionary = samples[frame][side]
				_check((sample.shoulder_offset as Vector2).distance_to(reference.shoulder_offset) <= POSITION_TOLERANCE,
					"key %02d %s shoulder stays fixed to neck-waist torso axis" % [frame, side])
				_check(absf(sample.upper_length - reference.upper_length) <= POSITION_TOLERANCE,
					"key %02d %s upper arm length stays fixed" % [frame, side])
				_check(absf(sample.forearm_length - reference.forearm_length) <= POSITION_TOLERANCE,
					"key %02d %s forearm length stays fixed" % [frame, side])
		_verify_shoulder_rotation(left, right, frame, "left")
		_verify_shoulder_rotation(right, left, frame, "right")

	var left_angles: Array[float] = []
	var right_angles: Array[float] = []
	for sample in samples:
		left_angles.append(sample.left.swing_angle)
		right_angles.append(sample.right.swing_angle)
	var left_range := _angle_range(left_angles)
	var right_range := _angle_range(right_angles)
	var left_center := _angle_center(left_angles)
	var right_center := _angle_center(right_angles)
	print("MEASURED_ARMS left_range_deg=%.4f right_range_deg=%.4f left_upper=%.4f right_upper=%.4f left_forearm=%.4f right_forearm=%.4f" % [
		rad_to_deg(left_range), rad_to_deg(right_range), samples[0].left.upper_length,
		samples[0].right.upper_length, samples[0].left.forearm_length, samples[0].right.forearm_length])
	_check(left_range > deg_to_rad(5.0) and right_range > deg_to_rad(5.0), "both arms actually swing relative to torso")
	_check(absf(left_range - right_range) <= ANGLE_TOLERANCE, "left and right upper arm swing ranges are equal")
	for frame in samples.size():
		var left_deviation := left_angles[frame] - left_center
		var right_deviation := right_angles[frame] - right_center
		_check(absf(left_deviation + right_deviation) <= ANGLE_TOLERANCE,
			"key %02d left/right upper arms have opposite phase in torso coordinates" % frame)
		var opposite_frame := (frame + samples.size() / 2) % samples.size()
		_check(absf(left_deviation - (right_angles[opposite_frame] - right_center)) <= ANGLE_TOLERANCE,
			"key %02d opposite arm matches after half cycle" % frame)
	rig.queue_free()
	await process_frame
	if failures == 0:
		print("PASS: actual game rig shoulder pivots, fixed arm lengths, equal opposite swing and independent descendant chains")
	else:
		printerr("FAIL: %d actual game arm checks" % failures)
	quit(0 if failures == 0 else 1)


func _arm_nodes(neck: Bone2D, side: String) -> Array[Bone2D]:
	var shoulder := neck.get_node(side + "Shoulder") as Bone2D
	var elbow := shoulder.get_node(side + "Elbow") as Bone2D
	var wrist := elbow.get_node(side + "Wrist") as Bone2D
	var fingers := wrist.get_node(side + "Fingers") as Bone2D
	return [shoulder, elbow, wrist, fingers]


func _sample_arm(arm: Array[Bone2D], neck_position: Vector2, torso_down: Vector2, torso_side: Vector2) -> Dictionary:
	var shoulder_offset := arm[0].global_position - neck_position
	var upper := arm[1].global_position - arm[0].global_position
	var forearm := arm[2].global_position - arm[1].global_position
	return {"shoulder_offset": Vector2(shoulder_offset.dot(torso_side), shoulder_offset.dot(torso_down)),
		"upper_length": upper.length(), "forearm_length": forearm.length(),
		"swing_angle": atan2(upper.dot(torso_side), upper.dot(torso_down))}


func _verify_shoulder_rotation(arm: Array[Bone2D], other_arm: Array[Bone2D], frame: int, side: String) -> void:
	var shoulder := arm[0]
	var pivot := shoulder.global_position
	var original_rotation := shoulder.rotation
	var original_positions: Array[Vector2] = []
	var other_transforms: Array[Transform2D] = []
	for bone in arm:
		original_positions.append(bone.global_position)
	for bone in other_arm:
		other_transforms.append(bone.global_transform)
	shoulder.rotation += SHOULDER_TURN
	for index in range(1, arm.size()):
		var expected := pivot + (original_positions[index] - pivot).rotated(SHOULDER_TURN)
		_check(arm[index].global_position.distance_to(expected) <= POSITION_TOLERANCE,
			"key %02d rotating %s shoulder carries %s around that pivot" % [frame, side, arm[index].name])
	for index in other_arm.size():
		_check(other_arm[index].global_transform.is_equal_approx(other_transforms[index]),
			"key %02d rotating %s shoulder leaves other %s independent" % [frame, side, other_arm[index].name])
	shoulder.rotation = original_rotation


func _angle_range(angles: Array[float]) -> float:
	return angles.max() - angles.min()


func _angle_center(angles: Array[float]) -> float:
	return (angles.max() + angles.min()) * 0.5


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
