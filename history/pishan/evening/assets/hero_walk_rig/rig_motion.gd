extends Node2D

# Keep the existing art and editable native tracks. Each instance owns its library.
const FOOT_Y := 1185.0
const UPPER_LEG := 260.0
const LOWER_LEG := 255.0
var motion_state: StringName = &"idle"
var _was_grounded := true
var _landing_time := 0.0
var _sole_samples: Dictionary = {}
var _art_parts: Array = []
var _joints: Dictionary = {}
var _art_sprites: Dictionary = {}
var _motion_reference: Dictionary = {}
@onready var animation_player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	_art_parts = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hero_walk_rig/rig_assets.json")).parts
	_motion_reference = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hero_walk_rig/motion_reference.json"))
	for part in _art_parts:
		_art_sprites[String(part.name)] = find_child(String(part.name).to_pascal_case()+"Sprite",true,false)
	for bone in find_children("*","Bone2D",true,false):
		_joints[String(bone.get_meta("joint_name"))] = bone
	_refine_walk()
	_create_idle_animation()
	_create_action_poses()
	animation_player.mixer_applied.connect(_refresh_art)
	_force_idle()

func update_motion(grounded: bool, speed: float, vertical_speed: float, wall_contact: bool, delta: float) -> void:
	if grounded and not _was_grounded:
		_landing_time = 0.12
	else:
		_landing_time = maxf(0.0,_landing_time-delta)
	_was_grounded = grounded
	if not grounded:
		_landing_time = 0.0
		_set_motion(&"wall" if wall_contact else (&"rise" if vertical_speed < -25.0 else &"fall"))
	elif absf(speed) > 0.01:
		play_walk()
	elif _landing_time > 0.0:
		_set_motion(&"land")
	else:
		show_idle()


func play_walk() -> void:
	_set_motion(&"walk")


func show_idle() -> void:
	_set_motion(&"idle")

func _set_motion(next: StringName) -> void:
	if motion_state == next:
		if next == &"walk" and not animation_player.is_playing():
			animation_player.play(&"walk")
		return
	motion_state = next
	animation_player.play(next,0.08)


func pause_motion() -> void:
	animation_player.pause()

func reset_motion() -> void:
	_was_grounded = true
	_landing_time = 0.0
	_force_idle()

func _force_idle() -> void:
	motion_state = &"idle"
	# Pausing during a blend would freeze the previous pose on a fresh spawn.
	animation_player.play(&"idle",0.0)
	animation_player.seek(0.0,true)
	animation_player.pause()

func _track(animation: Animation, suffix: String) -> int:
	for index in animation.get_track_count():
		if String(animation.track_get_path(index)).ends_with(suffix):
			return index
	return -1

func _refine_walk() -> void:
	var walk := animation_player.get_animation(&"walk").duplicate(true) as Animation
	var library := AnimationLibrary.new()
	library.add_animation(&"walk",walk)
	animation_player.remove_animation_library(&"")
	animation_player.add_animation_library(&"",library)
	for track in walk.get_track_count():
		walk.track_set_interpolation_type(track,Animation.INTERPOLATION_LINEAR)
	for side in ["Left","Right"]:
		for segment in [["Knee", "Thigh", UPPER_LEG],["Ankle", "Shin", LOWER_LEG]]:
			var position_track := _track(walk,"/%s%s:position" % [side,segment[0]])
			var skin_track := _track(walk,"/%s%sAttachment:scale" % [side,segment[1]])
			for key in walk.track_get_key_count(position_track):
				var position_value: Vector2 = walk.track_get_key_value(position_track,key)
				var skin_scale: Vector2 = walk.track_get_key_value(skin_track,key)
				var factor: float = float(segment[2])/position_value.length()
				walk.track_set_key_value(position_track,key,position_value*factor)
				walk.track_set_key_value(skin_track,key,Vector2(skin_scale.x,skin_scale.y*factor))
	for key in walk.track_get_key_count(0):
		_align_feet(&"walk",key,false)


func _create_idle_animation() -> void:
	if animation_player.has_animation(&"idle"):
		return
	# Average the opposite contact poses to bring the legs and arms toward rest.
	# Keep the complete attachment tracks so changing textures never breaks joints.
	var walk := animation_player.get_animation(&"walk")
	var idle := Animation.new()
	idle.length = 0.12
	for track in walk.get_track_count():
		var new_track := idle.add_track(walk.track_get_type(track))
		idle.track_set_path(new_track, walk.track_get_path(track))
		idle.track_set_interpolation_type(new_track, Animation.INTERPOLATION_NEAREST)
		var first: Variant = walk.track_get_key_value(track, 0)
		var opposite: Variant = walk.track_get_key_value(track, 6)
		var resting: Variant = first
		if first is Vector2:
			resting = first.lerp(opposite, 0.5)
		elif first is float:
			resting = lerp_angle(first, opposite, 0.5) if String(walk.track_get_path(track)).ends_with(":rotation") else lerpf(first, opposite, 0.5)
		idle.track_insert_key(new_track, 0.0, resting)
	animation_player.get_animation_library(&"").add_animation(&"idle", idle)
	# A resting stance should not retain the bent knees of a walking contact.
	_set_rotation(idle,"LeftHip",PI+0.02)
	_set_rotation(idle,"RightHip",PI-0.025)
	_set_rotation(idle,"LeftKnee",-0.08)
	_set_rotation(idle,"RightKnee",-0.06)
	_align_feet(&"idle",0,true)

func _set_rotation(animation: Animation, bone: String, value: float) -> void:
	var track := _track(animation,"/"+bone+":rotation")
	animation.track_set_key_value(track,0,value)

func _create_action_poses() -> void:
	var offsets := {
		&"rise": {"LeftHip":0.50,"LeftKnee":-0.65,"RightHip":-0.25,"RightKnee":-0.30,"LeftShoulder":-0.28,"RightShoulder":0.28,"LeftElbow":0.18,"RightElbow":0.18},
		&"fall": {"LeftHip":0.15,"LeftKnee":-0.25,"RightHip":-0.12,"RightKnee":-0.25,"LeftShoulder":0.4,"RightShoulder":-0.4,"LeftElbow":0.3,"RightElbow":0.3},
		&"land": {"LeftHip":0.18,"LeftKnee":-0.35,"RightHip":0.12,"RightKnee":-0.3,"LeftShoulder":-0.12,"RightShoulder":0.12},
		&"wall": {"LeftHip":0.9,"LeftKnee":-1.3,"RightHip":0.3,"RightKnee":-0.8,"LeftShoulder":2.0,"RightShoulder":1.75,"LeftElbow":0.55,"RightElbow":-0.7}
	}
	var idle := animation_player.get_animation(&"idle")
	for key in offsets:
		var pose := idle.duplicate(true) as Animation
		pose.resource_name = key
		for bone in offsets[key]:
			var track := _track(pose,"/"+String(bone)+":rotation")
			pose.track_set_key_value(track,0,float(pose.track_get_key_value(track,0))+float(offsets[key][bone]))
		if _motion_reference.poses.has(String(key)):
			_retarget_reference_pose(pose,_motion_reference.poses[String(key)])
		animation_player.get_animation_library(&"").add_animation(key,pose)
		_align_feet(key,0,key == &"land")

func _reference_angle(reference: Dictionary, from: String, to: String) -> float:
	return (Vector2(reference[to][0],reference[to][1])-Vector2(reference[from][0],reference[from][1])).angle()

func _retarget_reference_pose(pose: Animation, reference: Dictionary) -> void:
	var torso := _reference_angle(reference,"waist","neck")
	var waist_rotation := wrapf(torso+PI/2.0,-PI,PI)
	var waist_track := _track(pose,"/Waist:rotation")
	var old_waist: float = pose.track_get_key_value(waist_track,0)
	_set_rotation(pose,"Waist",waist_rotation)
	# Keep the face readable while the torso leans into the source action.
	var head_track := _track(pose,"/Head:position")
	var head: Vector2 = pose.track_get_key_value(head_track,0)
	pose.track_set_key_value(head_track,0,head.rotated(old_waist-waist_rotation))
	var neck_rotation: float = pose.track_get_key_value(_track(pose,"/Neck:rotation"),0)
	for side in ["Left","Right"]:
		var prefix: String = String(side).to_lower()+"_"
		var thigh := _reference_angle(reference,prefix+"hip",prefix+"knee")
		var shin := _reference_angle(reference,prefix+"knee",prefix+"ankle")
		_set_rotation(pose,side+"Hip",thigh+PI/2.0)
		_set_rotation(pose,side+"Knee",wrapf(shin-thigh,-PI,PI))
		var idle := animation_player.get_animation(&"idle")
		var idle_ankle: float = idle.track_get_key_value(_track(idle,"/"+side+"Ankle:rotation"),0)
		var idle_hip: float = idle.track_get_key_value(_track(idle,"/"+side+"Hip:rotation"),0)
		var idle_knee: float = idle.track_get_key_value(_track(idle,"/"+side+"Knee:rotation"),0)
		var foot_angle := deg_to_rad(float(reference[prefix+"foot_angle_degrees"]))
		_set_rotation(pose,side+"Ankle",idle_ankle+(-PI/2.0+idle_hip+idle_knee-shin)+foot_angle-PI)
		var upper := _reference_angle(reference,prefix+"shoulder",prefix+"elbow")
		var forearm := _reference_angle(reference,prefix+"elbow",prefix+"wrist")
		_set_rotation(pose,side+"Shoulder",wrapf(upper-torso-neck_rotation,-PI,PI))
		_set_rotation(pose,side+"Elbow",wrapf(forearm-upper,-PI,PI))

func _align_feet(animation_name: StringName, key: int, flatten: bool) -> void:
	var animation := animation_player.get_animation(animation_name)
	var time := animation.track_get_key_time(0,key)
	animation_player.play(animation_name,0.0)
	animation_player.seek(time,true)
	animation_player.pause()
	if flatten:
		for side in ["Left","Right"]:
			var ankle := get_node("Skeleton2D/Pelvis/%sHip/%sKnee/%sAnkle" % [side,side,side]) as Bone2D
			var heel := ankle.get_node(side+"Heel") as Bone2D
			var toe := ankle.get_node(side+"Toe") as Bone2D
			var axis := to_local(toe.global_position)-to_local(heel.global_position)
			var track := _track(animation,"/"+side+"Ankle:rotation")
			animation.track_set_key_value(track,key,ankle.rotation+wrapf(PI-axis.angle(),-PI,PI))
		animation_player.seek(time,true)
	_retarget_art(animation,key)
	animation_player.seek(time,true)
	var sole_y := -INF
	for side in ["Left","Right"]:
		var sprite := get_node("Skeleton2D/Pelvis/%sHip/%sKnee/%sAnkle/%sHeel/%sShoeAttachment/%sShoeSprite" % [side,side,side,side,side,side]) as Sprite2D
		if not _sole_samples.has(side):
			var image := sprite.texture.get_image()
			if image.is_compressed(): image.decompress()
			var points := PackedVector2Array()
			for x in range(0,image.get_width(),2):
				for y in range(image.get_height()-1,-1,-1):
					if image.get_pixel(x,y).a > 0.5:
						points.append(Vector2(x,y))
						break
			_sole_samples[side] = points
		for point in _sole_samples[side]:
			sole_y = maxf(sole_y,to_local(sprite.to_global(point)).y)
	var pelvis_track := _track(animation,"/Pelvis:position")
	var pelvis: Vector2 = animation.track_get_key_value(pelvis_track,key)
	animation.track_set_key_value(pelvis_track,key,pelvis+Vector2(0,FOOT_Y-sole_y))

func _retarget_art(animation: Animation, key: int) -> void:
	# Fit each original cutout to its documented joint anchors. Averaging node
	# transforms independently left visible gaps at the neck and shoe cuffs.
	for part in _art_parts:
		var sprite_name := String(part.name).to_pascal_case()+"Sprite"
		var sprite := _art_sprites[String(part.name)] as Sprite2D
		var track := _track(animation,"/"+sprite_name+":transform")
		animation.track_set_key_value(track,key,_part_transform(sprite,part))

func _refresh_art() -> void:
	# Animation blending interpolates independent attachment transforms. Refit
	# after the mixer applies bones so cutout anchors stay joined between keys.
	for part in _art_parts:
		var sprite := _art_sprites[String(part.name)] as Sprite2D
		sprite.transform = _part_transform(sprite,part)

func _part_transform(sprite: Sprite2D, part: Dictionary) -> Transform2D:
	var p0 := Vector2(part.p0[0],part.p0[1])
	var p1 := Vector2(part.p1[0],part.p1[1])
	var a := to_local(_joints[String(part.target0)].global_position)
	var b := to_local(_joints[String(part.target1)].global_position)
	var source_axis := (p1-p0).normalized()
	var source_normal := source_axis.orthogonal()
	var along := (b-a)/(p1-p0).length()
	var across := (b-a).normalized().orthogonal()*float(part.width_scale)
	var x := along*source_axis.x+across*source_normal.x
	var y := along*source_axis.y+across*source_normal.y
	var desired := Transform2D(x,y,a-x*p0.x-y*p0.y)
	var rig_to_parent: Transform2D = sprite.get_parent().global_transform.affine_inverse()*global_transform
	return rig_to_parent*desired
