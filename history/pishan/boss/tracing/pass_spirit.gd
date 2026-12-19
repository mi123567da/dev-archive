extends RefCounted

const INK: Color = Color("0c1925")
const INDIGO: Color = Color("203549")
const PINE: Color = Color("235456")
const JADE: Color = Color("4f9990")
const CELADON: Color = Color("a2ddc5")
const MOON: Color = Color("f1fff5")
const SEA: Color = Color("396982")
const SKY: Color = Color("a3d7de")
const ICE: Color = Color("70f5f1")
const UMBER: Color = Color("45232a")
const RUST: Color = Color("963932")
const CINNABAR: Color = Color("ed6644")
const BRONZE: Color = Color("aa6235")
const GOLD: Color = Color("ffc56a")
const LIGHT: Color = Color("fff1ba")
const RING_BASE: Color = Color("af834eaa")
const HURT_DURATION: float = 0.14


class Brush:
	var captures := []
	var vertices: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	func wash(shadow: Color, path: Array, light: Color = Color.TRANSPARENT) -> void:
		captures.append([path,"#"+light.to_html(false) if light.a!=0 else "#"+shadow.to_html(false),"#"+shadow.to_html(false)])
		var shape: PackedVector2Array = PackedVector2Array()
		var top: float = INF
		var bottom: float = -INF
		for index in range(0, path.size(), 2):
			var point: Vector2 = Vector2(float(path[index]), float(path[index + 1]))
			shape.append(point)
			var depth: float = point.y - point.x * 0.32
			top = minf(top, depth)
			bottom = maxf(bottom, depth)
		var triangles: PackedInt32Array = Geometry2D.triangulate_polygon(shape)
		assert(not triangles.is_empty(), "Invalid spirit outline")
		var offset: int = vertices.size()
		for vertex in triangles:
			indices.append(offset + vertex)
		vertices.append_array(shape)
		for point in shape:
			var shade: float = (point.y - point.x * 0.32 - top) / maxf(0.01, bottom - top)
			colors.append(shadow if light.a == 0.0 else light.lerp(shadow, shade))

	func finish() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.set_meta("brush",captures)
		captures=[]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		vertices.clear()
		colors.clear()
		indices.clear()
		return mesh


static var _boot: ArrayMesh
static var _scarf: ArrayMesh
static var _stone_coat: ArrayMesh
static var _stone_fist: ArrayMesh
static var _hat: ArrayMesh
static var _silk: ArrayMesh
static var _robe: ArrayMesh
static var _plume: ArrayMesh
static var _crane_mask: ArrayMesh
static var _sleeve: ArrayMesh
static var _hoof: ArrayMesh
static var _cord: ArrayMesh
static var _cuirass: ArrayMesh
static var _bracer: ArrayMesh
static var _horned_mask: ArrayMesh

var _tint: Color
var _hurt: float
var _gather: float
var _release: float
var _breath: float
var _flutter: float
var _stride: float
var _lift: float


func _init() -> void:
	if _boot == null:
		_build_stone_guard()
		_build_crane()
		_build_mountain_ghost()
		_weapon()


func paint(c: Node2D) -> void:
	var health: int = int(c.get(&"health"))
	var state: String = String(c.get(&"state"))
	if health <= 0 or state == "dead":
		return
	var kind: String = String(c.get(&"kind"))
	var guardian: bool = kind == "guardian"
	var elapsed: float = maxf(0.0, float(c.get(&"state_time")))
	var progress: float = 0.0
	if state == "windup":
		progress = clampf(elapsed / maxf(0.001, float(c.get(&"warning_duration"))), 0.0, 1.0)
	last_parts.clear()
	_hurt = sin(PI * clampf(float(c.get(&"_hurt_time")) / HURT_DURATION, 0.0, 1.0))
	_alert = sin(PI*clampf(elapsed/0.16,0.0,1.0)) if state in ["windup","chase"] else 0.0
	_swing = smoothstep(0.87,1.0,progress)
	_gather = smoothstep(0.0, 1.0, progress)
	_release = 1.0 - smoothstep(0.075, 0.42, elapsed) if state == "recover" else 0.0
	_breath = sin(elapsed * (2.5 if guardian else 3.4))
	_flutter = sin(elapsed * 5.1 + 0.6)
	var gait: float = 0.0
	if state == "patrol" or state == "chase" or state == "return":
		gait = 0.65 if state == "patrol" else 1.0
	var pace: float = float(c.get(&"stride_phase"))
	_stride = sin(pace) * gait
	_lift = cos(pace) * gait
	_tint = Color(1.0+0.4*_hurt,1.0+0.6*_hurt,1.0+0.7*_hurt) if show_fx else Color.WHITE
	last_facing = _facing(c,state)
	sink.draw_set_transform(Vector2.ZERO, 0.0, Vector2(_facing(c, state), 1.0))
	match kind:
		"ranged":
			_paint_crane(c)
		"guardian":
			_paint_ghost(c, c.get(&"attack_kind") == "slam")
		_:
			_paint_stone_guard(c, state == "chase")
	if _hurt > 0.0 and show_fx:
		var spark: Vector2 = Vector2(6.0 + 6.0 * (1.0 - _hurt), -39.0 if guardian else -31.0)
		var flare: Color = Color(MOON, _hurt)
		sink.draw_line(spark + Vector2(-9, 8), spark + Vector2(9, -8), flare, 2.6, true)
		sink.draw_line(spark + Vector2(-5, -5), spark + Vector2(5, 5), flare, 1.8, true)
	sink.draw_set_transform(Vector2.ZERO, 0.0)
	if state == "windup" and show_fx:
		_charge_ring(c, guardian, progress)
	if show_fx: _health_bar(c, guardian, health, maxi(1, int(c.get(&"max_health"))))


func _facing(c: Node2D, state: String) -> float:
	var direction: float = 0.0
	if state == "windup" or state == "recover":
		var locked: Variant = c.get(&"locked_target")
		if locked is Vector2:
			return -1.0 if locked.x < c.position.x else 1.0
	elif state == "patrol":
		var patrol: Variant = c.get(&"_patrol_direction")
		if patrol != null:
			direction = float(patrol)
	elif state == "return":
		var home: Variant = c.get(&"home")
		if home is Vector2:
			direction = home.x - c.position.x
	if is_zero_approx(direction):
		var player: Variant = c.get(&"target_player")
		if is_instance_valid(player) and player is Node2D:
			direction = (player as Node2D).position.x - c.position.x
	return 1.0 if direction > 0.0 else -1.0


func _part(c: Node2D, mesh: ArrayMesh, at: Vector2, angle: float = 0.0, side: float = 1.0) -> void:
	last_parts.append([mesh,at,angle,side])
	sink.draw_mesh(mesh, null, Transform2D(angle, Vector2(side, 1.0), 0.0, at), _tint)



var last_parts: Array = []
var last_facing := 1.0
var impact_tip := Vector2.ZERO
var show_fx := true
var _swing := 0.0
var _alert := 0.0
static var _glaive: ArrayMesh

func spawn_exit(c: Node2D) -> void:
	if last_parts.is_empty() or c.get_parent() == null:
		return
	var echo = preload("res://combat/encounters_v2/spirit_exit.gd").new()
	echo.pieces = last_parts.duplicate()
	echo.facing = last_facing
	echo.position = c.position
	c.get_parent().call_deferred("add_child",echo)

func _weapon() -> void:
	var b := Brush.new()
	b.wash(INK,[-11,-2.7,60,-3.3,63,2.8,-11,2.7])
	b.wash(BRONZE,[-9,-1.7,61,-2.1,62,1.5,-9,1.3],LIGHT)
	b.wash(INK,[50,-4,57,-8,61,-13,66,-10,77,-9,87,-4,92,0,88,6,79,10,72,12,68,6,60,4,53,6])
	b.wash(PINE,[55,-3,62,-10,69,-7,78,-7,90,0,79,8,74,10,69,4,59,2],MOON)
	b.wash(JADE,[65,-6,76,-7,90,0,80,3,72,1],MOON)
	b.wash(INDIGO,[66,0,81,1,74,7,69,3])
	b.wash(GOLD,[56,-6,60,-9,61,5,56,6],LIGHT)
	b.wash(GOLD,[51,-3,54,-3,54,4,51,4],LIGHT)
	b.wash(RUST,[55,4,60,5,55,13,47,19,51,11,46,13],CINNABAR)
	_glaive=b.finish()

func _paint_stone_guard(c: Node2D, chasing: bool) -> void:
	# The outer point of the blade reaches (109,-36) on the slash signal.
	var gather := _gather*(1.0-_swing)
	var lean := (1.1 if chasing else 0.0)-4.5*gather+4.5*maxf(_release,_swing)-3.0*_hurt
	var drop := 0.65*_breath-absf(_lift)+5.0*gather+2.0*_release-2.2*_alert
	var torso := Vector2(lean,drop)
	_part(c,_boot,Vector2(-8.5-6.0*_stride-3.0*gather,-4.2*maxf(0.0,-_lift)))
	_part(c,_boot,Vector2(8.5+6.0*_stride+2.0*_release,-4.2*maxf(0.0,_lift)))
	_part(c,_scarf,torso+Vector2(-5.5,-35),0.14*_flutter+0.38*gather-0.24*_release)
	_part(c,_stone_coat,torso,-0.045*_release+0.08*gather)
	var head := torso+Vector2(0,-44+0.32*_breath-1.5*_alert)
	sink.draw_line(torso+Vector2(-15,-13),torso+Vector2(-10,-21),CELADON,1.4,true)
	var hand := torso+Vector2(9.0-2.0*_stride,-26.0)
	var angle := -0.47+0.08*_stride-0.15*_alert
	hand=hand.lerp(Vector2(0,-42),gather).lerp(Vector2(17,-36),_release)
	angle=lerpf(lerpf(angle,-2.41,gather),0.0,_release)
	# Rotate through the overhead arc on the final six physics ticks.
	if _swing > 0:
		hand=Vector2(0,-42).lerp(Vector2(17,-36),_swing)
		angle=lerpf(-2.41,0.0,_swing)
	_arm(c,torso+Vector2(5,-30),hand,PINE,CELADON,1.0)
	_part(c,_glaive,hand,angle)
	impact_tip=hand+Vector2.from_angle(angle)*92.0
	_part(c,_hat,head,0.15*gather-0.12*_hurt-0.1*_alert)
	_part(c,_stone_fist,hand,angle*0.17+0.12*_stride)
	sink.draw_circle(head+Vector2(6.5,1),1.35,MOON.lerp(GOLD,_gather))

func _arm(c: Node2D, shoulder: Vector2, wrist: Vector2, color: Color, rim: Color, side: float) -> void:
	var elbow := shoulder.lerp(wrist,0.52)+Vector2(side*3.0,3.8)
	sink.draw_polyline(PackedVector2Array([shoulder,elbow,wrist]),INK,8.5,true)
	sink.draw_polyline(PackedVector2Array([shoulder,elbow,wrist]),color,6.0,true)
	sink.draw_line(elbow+Vector2(0,-2),wrist+Vector2(0,-2),rim,1.4,true)

func _paint_crane(c: Node2D) -> void:
	var draw := _gather*(1.0-_swing)
	var toss := maxf(_swing,_release)
	var drift := 1.45*_breath-absf(_stride)-3.4*draw-2.8*_alert
	var torso := Vector2(0.8*_stride-3.0*_hurt+2.0*toss-2.5*draw,drift)
	_part(c,_silk,torso+Vector2(-4.5,-34),0.12*_flutter-0.065+0.56*draw-0.29*toss)
	_part(c,_robe,torso)
	var head := torso+Vector2(1,-42+0.35*_breath)
	_part(c,_plume,head+Vector2(1.75,1.25),0.085*_flutter+0.57*draw-0.18*_alert)
	_part(c,_crane_mask,head,-0.14*draw+0.14*toss)
	sink.draw_circle(head+Vector2(5.2,-0.5),1.35,MOON)
	# The sleeve unwinds around a stationary bead. The launch origin belongs to the controller.
	var pearl := (torso+Vector2(14,-29)).lerp(Vector2(22,-51),_gather).lerp(Vector2(0,-36),toss)
	var hand := pearl+Vector2(-2,5)
	sink.draw_line(torso+Vector2(-10,-7),torso+Vector2(-5,-20),SKY,1.5,true)
	_arm(c,torso+Vector2(5,-30),hand,SEA,SKY,1.0)
	_part(c,_sleeve,hand,-0.71*draw+0.48*toss)
	impact_tip=pearl
	if show_fx:
		_spirit_light(c,pearl,ICE,2.6+1.8*_gather)

func _paint_ghost(c: Node2D, slam: bool) -> void:
	var impact := maxf(_swing,_release)
	var heave := _gather*(1.0-impact) if slam else 0.0
	var cast := _gather*(1.0-impact) if not slam else 0.0
	var land := impact if slam else 0.0
	var drop := 0.85*_breath-0.8*absf(_lift)-3.0*heave+2.6*cast+6.4*land-1.5*_alert
	var torso := Vector2(0.6*_stride-2.8*_hurt+1.9*impact,drop)
	_part(c,_hoof,Vector2(-10.0-3.0*_stride,-3.8*maxf(0.0,-_lift)),0.0,-1.0)
	_part(c,_hoof,Vector2(10.0+3.0*_stride,-3.8*maxf(0.0,_lift)))
	_part(c,_cord,torso+Vector2(-4,-31),0.065*_flutter+0.4*heave-0.2*land)
	var rear := torso+Vector2(-15-9*heave,-29-33*heave+2.5*_stride)
	var fist := torso+Vector2(15+9*heave+8*cast,-29-33*heave-2.5*_stride-10*cast)
	rear=rear.lerp(Vector2(-21,-12),land)
	fist=fist.lerp(Vector2(21,-12) if slam else Vector2(-2,-34),impact)
	_arm(c,torso+Vector2(-13,-34),rear,RUST,GOLD,-1.0)
	_arm(c,torso+Vector2(13,-34),fist,RUST,GOLD,1.0)
	_part(c,_cuirass,torso)
	_part(c,_bracer,rear,-0.34*heave,-1.0)
	sink.draw_line(torso+Vector2(-14,-14),torso+Vector2(-11,-22),GOLD,1.5,true)
	var head := torso+Vector2(1.0-0.8*cast,-49.0+0.4*_breath+2.0*cast)
	_part(c,_horned_mask,head,-0.12*heave+0.16*land)
	_part(c,_bracer,fist,0.34*heave-0.36*cast)
	sink.draw_circle(head,1.55,LIGHT)
	sink.draw_circle(head+Vector2(9,-1),1.25,LIGHT)
	impact_tip=fist+(Vector2(0,12) if slam else Vector2(2,-2))
	if (cast>0 or (not slam and impact>0)) and show_fx:
		_spirit_light(c,impact_tip,GOLD,1.5+3.0*maxf(cast,impact))


func _spirit_light(c: Node2D, at: Vector2, glow: Color, radius: float) -> void:
	sink.draw_circle(at, radius + 2.0, Color(glow, 0.23))
	sink.draw_circle(at, radius, glow)
	sink.draw_circle(at + Vector2(0.4, -0.5), radius * 0.56, MOON)


func _charge_ring(c: Node2D, guardian: bool, progress: float) -> void:
	var center: Vector2 = Vector2(0, -39 if guardian else -34)
	var radius: float = 42.0 if guardian else 37.0
	var start: float = -PI * 0.5
	var finish: float = start + TAU * progress
	sink.draw_arc(center, radius, start, start + TAU, 49, RING_BASE, 1.8, true)
	if progress > 0.0:
		var samples: int = maxi(2, ceili(progress * 48.0) + 1)
		sink.draw_arc(center, radius, start, finish, samples, INK, 5.2, true)
		sink.draw_arc(center, radius, start, finish, samples, GOLD, 3.4, true)
	var tip: Vector2 = center + Vector2.from_angle(finish) * radius
	sink.draw_circle(tip, 3.1, GOLD)
	sink.draw_circle(tip, 1.9, LIGHT)


func _health_bar(c: Node2D, guardian: bool, health: int, capacity: int) -> void:
	var width: float = 64.0 if guardian else 48.0
	var corner: Vector2 = Vector2(-0.5 * width, -94.0 if guardian else (-148.0 if c.get(&"kind") == "melee" else -84.0))
	var filled: float = width * clampf(float(health) / float(capacity), 0.0, 1.0)
	sink.draw_rect(Rect2(corner - Vector2(2, 2), Vector2(width + 4, 9)), INK)
	sink.draw_rect(Rect2(corner, Vector2(width, 5)), UMBER)
	sink.draw_rect(Rect2(corner, Vector2(filled, 5)), CINNABAR.lerp(LIGHT, _hurt))
	sink.draw_rect(Rect2(corner, Vector2(filled, 1.5)), GOLD)
	var divisions: int = 4 if guardian else mini(3, capacity)
	for index in range(1, divisions):
		var notch: Vector2 = corner + Vector2(width * float(index) / float(divisions), 0)
		sink.draw_rect(Rect2(notch, Vector2(1.2, 5)), INK)


static func _build_stone_guard() -> void:
	var brush: Brush = Brush.new()
	brush.wash(INK, [-5,-19, 5,-18, 4,-7, 9,-4, 9,0, -6,0, -6,-6, -4,-10])
	brush.wash(INDIGO, [-4,-16, 4,-15, 2,-7, -3,-6], JADE)
	brush.wash(BRONZE, [-4,-9, 3,-11, 3,-9, -4,-7], GOLD)
	brush.wash(PINE, [-4,-5, 2,-6, 7,-3, 6,-2, -4,-2], JADE)
	brush.wash(CELADON, [1,-6, 6,-5, 8,-3, 4,-4])
	_boot = brush.finish()

	brush.wash(RUST, [3,-3, 0,3, -8,6, -11,9, -12,14, -14,9, -13,5, -6,1], CINNABAR)
	brush.wash(GOLD, [-14,8, -11,7, -12,9, -14,10], LIGHT)
	brush.wash(RUST, [1,-1, -5,2, -11,2, -15,-1, -14,-7, -10,-4, -5,-5, 2,-4], CINNABAR)
	brush.wash(GOLD, [-14,-7, -10,-4, -4,-5, -9,-2])
	_scarf = brush.finish()

	brush.wash(INK, [-9,-38, 6,-39, 14,-31, 12,-24, 17,-10, 6,-13, 0,-7, -8,-12, -18,-9, -13,-22, -18,-26, -16,-34])
	brush.wash(PINE, [-10,-25, 9,-24, 15,-12, 5,-16, 0,-10, -8,-15, -15,-12], JADE)
	brush.wash(INDIGO, [-7,-23, -1,-23, -2,-12, -7,-17, -14,-13], PINE)
	brush.wash(CELADON, [-11,-21, -9,-22, -11,-16, -15,-12])
	brush.wash(INK, [-8,-14, -1,-21, 7,-17, 0,-9])
	brush.wash(PINE, [-5,-15, 0,-21, 6,-17, 0,-11], CELADON)
	brush.wash(INDIGO, [-9,-36, 7,-36, 12,-29, 7,-22, -9,-22, -14,-29], JADE)
	brush.wash(PINE, [-5,-35, 5,-28, 2,-25, -9,-34], CELADON)
	brush.wash(JADE, [9,-35, 10,-32, 1,-23, -4,-23], MOON)
	brush.wash(INK, [-11,-36, -4,-34, -8,-26, -14,-22, -19,-27, -17,-33])
	brush.wash(PINE, [-11,-35, -6,-33, -10,-28, -17,-27, -16,-32], CELADON)
	brush.wash(INDIGO, [-16,-27, -10,-28, -14,-24], JADE)
	brush.wash(GOLD, [-17,-32, -12,-35, -8,-35, -13,-33])
	brush.wash(UMBER, [-11,-24, 8,-24, 9,-21, -1,-19, -10,-20])
	brush.wash(BRONZE, [-10,-23, 9,-24, 7,-22, -9,-21], GOLD)
	brush.wash(GOLD, [0,-22, 3,-25, 6,-22, 3,-18], LIGHT)
	brush.wash(PINE, [2,-22, 3,-23, 4,-22, 3,-20])
	brush.wash(UMBER, [-10,-40, 10,-39, 9,-34, 3,-31, -7,-33, -12,-36])
	brush.wash(RUST, [-10,-39, 0,-37, 10,-39, 7,-35, 3,-33, -6,-34, -11,-37], CINNABAR)
	brush.wash(CINNABAR, [-10,-37, -1,-35, 6,-35, 1,-33, -6,-34], GOLD)
	_stone_coat = brush.finish()

	brush.wash(INK, [-9,-4, -3,-8, 4,-8, 8,-3, 7,4, 2,8, -5,6, -8,3])
	brush.wash(INDIGO, [-8,-3, -4,-6, 0,4, -4,5, -7,2], JADE)
	brush.wash(BRONZE, [-5,-6, -3,-7, 1,6, -2,5], LIGHT)
	brush.wash(PINE, [-2,-6, 4,-7, 7,-3, 5,3, 1,5], CELADON)
	brush.wash(MOON, [-2,-6, 4,-7, 6,-4, 3,-5])
	brush.wash(INDIGO, [0,-1, 5,-3, 2,0, 3,3])
	_stone_fist = brush.finish()

	brush.wash(INK, [-12,-5, 12,-6, 13,2, 9,7, 3,9, -8,6, -11,2, -15,5])
	brush.wash(INDIGO, [-9,-1, -5,4, 2,6, 8,5, 3,8, -6,6], PINE)
	brush.wash(JADE, [10,1, 12,0, 11,4, 7,6])
	brush.wash(ICE, [-3,-0.5, 0,0, 1,2.5, -2,2], MOON)
	brush.wash(ICE, [3,1, 10,-1, 8,2, 4,3], MOON)
	brush.wash(INK, [-20.5,-3, -12,-9, -5,-14, -4,-16, 2,-17, 5,-14, 14,-9, 21,-6, 20,-3, 10,-2, -7,0, -18,0])
	brush.wash(PINE, [-20,-3, -10,-9, -3,-15, 2,-15, 10,-10, 20,-5, 7,-5, -7,-3], CELADON)
	brush.wash(INDIGO, [-19,-3, -11,-8, -3,-12, -9,-5], JADE)
	brush.wash(PINE, [-8,-4, -2,-13, 1,-14, -1,-5], JADE)
	brush.wash(JADE, [1,-14, 5,-12, 12,-6, 6,-6], MOON)
	brush.wash(PINE, [3,-14, 15,-7, 19,-6, 12,-6])
	brush.wash(JADE, [-14,-4, -4,-12, -11,-5], CELADON)
	brush.wash(JADE, [-5,-4, -2,-12, -3,-5], CELADON)
	brush.wash(GOLD, [1,-13, 4,-6, 3,-6], LIGHT)
	brush.wash(BRONZE, [-20,-3, -7,-4, 8,-6, 20,-6, 19,-4, 8,-4, -7,-2, -18,-1], LIGHT)
	brush.wash(GOLD, [-4,-14, -3,-16, 2,-17, 4,-14, 0,-12], LIGHT)
	brush.wash(GOLD, [-17,-2, -15,-2, -14,4, -16,6, -17,3], LIGHT)
	_hat = brush.finish()


static func _build_crane() -> void:
	var brush: Brush = Brush.new()
	brush.wash(INDIGO, [2,-4, -5,-2, -10,3, -11,8, -15,11, -10,11, -5,8, -1,3], SEA)
	brush.wash(SKY, [-1,-3, -5,0, -9,6, -14,10, -10,4, -8,0], MOON)
	brush.wash(INDIGO, [3,-2, 1,9, -5,14, -9,15, -12,19, -11,24, -14,27, -14,20, -12,14, -6,10, -4,3], SEA)
	brush.wash(SEA, [1,1, -1,8, -6,12, -10,14, -13,19, -12,15, -9,12, -5,9, -3,5], SKY)
	brush.wash(ICE, [-12,15, -7,10, -4,6, -6,11], MOON)
	brush.wash(SEA, [6,9, 3,17, -2,21, -7,23, -9,27, -7,31, -11,28, -10,23, -3,18], SKY)
	brush.wash(GOLD, [-9,25, -8,29, -5,32, -9,30, -10,28], LIGHT)
	_silk = brush.finish()

	brush.wash(INK, [-6,-37, 5,-36, 10,-30, 5,-23, 7,-17, 14,-9, 8,-10, 12,-4, 3,-8, -2,-2, -3,-8, -12,-5, -8,-16, -5,-22, -11,-28])
	brush.wash(INDIGO, [0,-27, 5,-23, 6,-16, 12,-10, 5,-12, 10,-6, 2,-10, -2,-4, -4,-15], SEA)
	brush.wash(SKY, [1,-23, 5,-21, 6,-16, 12,-10, 5,-13, 3,-16], MOON)
	brush.wash(SEA, [-4,-25, 2,-24, 0,-17, -4,-11, -11,-6, -8,-14], SKY)
	brush.wash(SKY, [-5,-21, -3,-19, -6,-12, -10,-8], MOON)
	brush.wash(ICE, [-1,-19, 1,-15, -2,-5, -3,-11], MOON)
	brush.wash(INDIGO, [-7,-34, 1,-38, 9,-31, 5,-22, -5,-23, -9,-28], SEA)
	brush.wash(SKY, [-5,-33, 0,-35, 6,-31, 2,-24], MOON)
	brush.wash(INDIGO, [-2,-33, 3,-29, 6,-32, 4,-26])
	brush.wash(SEA, [-13,-35, -7,-33, 1,-26, -6,-27, -15,-22, -11,-28], MOON)
	brush.wash(SKY, [-13,-35, -6,-34, -1,-29, -9,-31], MOON)
	brush.wash(INDIGO, [-7,-25, 6,-24, 5,-21, -5,-21])
	brush.wash(BRONZE, [-6,-25, 5,-24, 4,-22, -6,-23], LIGHT)
	brush.wash(GOLD, [-5,-23, -2,-26, 1,-23, -2,-20], LIGHT)
	brush.wash(GOLD, [-3,-21, -4,-16, -6,-14, -5,-18])
	_robe = brush.finish()

	brush.wash(INDIGO, [0,-5, -5,-11, -10,-16, -16,-18, -21,-17, -15,-14, -11,-8, -16,-9, -22,-7, -15,-5, -11,-1, -5,1])
	brush.wash(SEA, [0,-4, -6,-11, -11,-15, -16,-17, -21,-17, -15,-14, -9,-6, -5,-3], MOON)
	brush.wash(SKY, [-1,-6, -6,-12, -10,-16, -16,-18, -21,-17, -14,-16, -8,-12], MOON)
	brush.wash(INDIGO, [-13,-14, -9,-12, -3,-6, -8,-9])
	brush.wash(ICE, [-9,-7, -5,-1, 0,-3, -4,-4], MOON)
	brush.wash(SEA, [-3,-2, -10,-7, -17,-8, -22,-7, -16,-6, -11,-2], SKY)
	brush.wash(MOON, [-22,-7, -16,-9, -10,-7, -16,-7])
	brush.wash(GOLD, [-11,-8, -6,-7, -4,-4, -8,-5], LIGHT)
	_plume = brush.finish()

	brush.wash(INK, [-10,-5, -5,-8, 3,-9, 9,-5, 10,0, 14,4, 9,4, 5,9, -3,8, -8,5, -14,6, -10,1])
	brush.wash(SEA, [-8,-3, 4,-4, 7,4, 3,9, -4,8, -10,4], SKY)
	brush.wash(SKY, [-9,-3, -5,-7, 2,-8, 8,-5, 10,-3, 4,-2, 2,2, -5,6, -4,2, -10,4], MOON)
	brush.wash(INDIGO, [-4,-4, 4,-4, 9,-2, 7,2, 4,5, 0,1], INK)
	brush.wash(ICE, [-1,-2, 7,-2, 6,1, 3,2], MOON)
	brush.wash(BRONZE, [8,-2, 13,3, 8,2, 5,4], LIGHT)
	brush.wash(MOON, [-5,-5, 0,-9, 5,-8, 9,-5, 4,-5, 1,-3])
	brush.wash(RUST, [-3,-6, 1,-10, 5,-8, 3,-6], CINNABAR)
	brush.wash(SKY, [-12,0, -7,-3, -3,-2, -7,2, -13,5], MOON)
	brush.wash(GOLD, [-6,2, -3,-1, -1,2, -4,5], LIGHT)
	brush.wash(CINNABAR, [-5,5, -4,3, -3,8, -6,12], GOLD)
	_crane_mask = brush.finish()

	brush.wash(INK, [-13,-2, -10,0, -5,1, 1,-3, 7,-4, 5,0, 1,3, 3,10, 6,15, 0,12, 1,17, -6,12, -10,5])
	brush.wash(SEA, [-12,-1, -7,2, -3,2, -1,6, 4,13, -2,10, 0,15, -6,10], SKY)
	brush.wash(SKY, [-12,-1, -8,1, -4,2, -4,5, -1,10, -6,7], MOON)
	brush.wash(INDIGO, [-5,1, 0,-2, 1,5, 4,12, -1,7], SEA)
	brush.wash(BRONZE, [-5,1, 0,-3, 1,0, -4,4], GOLD)
	brush.wash(PINE, [0,-2, 3,-2, 6,-4, 4,0, 1,1], MOON)
	_sleeve = brush.finish()


static func _build_mountain_ghost() -> void:
	var brush: Brush = Brush.new()
	brush.wash(INK, [-7,-19, 6,-19, 7,-11, 6,-8, 10,-4, 10,0, -7,0, -8,-7, -6,-11])
	brush.wash(UMBER, [-5,-17, 5,-17, 5,-9, -3,-6, -6,-9], RUST)
	brush.wash(BRONZE, [-6,-12, 6,-15, 5,-11, -6,-9], GOLD)
	brush.wash(INDIGO, [-6,-6, 4,-8, 8,-4, 8,-2, -5,-2], JADE)
	brush.wash(BRONZE, [-1,-6, 1,-6, 0,-2, -3,-2], GOLD)
	brush.wash(GOLD, [4,-7, 8,-5, 9,-3, 5,-4], LIGHT)
	_hoof = brush.finish()

	brush.wash(PINE, [1,-3, 4,3, -4,10, -10,13, -14,19, -13,11, -6,5], JADE)
	brush.wash(JADE, [1,1, 1,5, -6,12, -11,14, -6,9], CELADON)
	brush.wash(BRONZE, [-5,9, -4,11, -9,15, -11,13], GOLD)
	brush.wash(PINE, [-9,14, -12,21, -11,25, -15,22, -14,18], CELADON)
	_cord = brush.finish()

	brush.wash(INK, [-9,-47, 9,-47, 18,-40, 19,-31, 12,-22, 16,-14, 8,-10, 1,-8, -14,-12, -11,-22, -18,-32, -17,-40])
	brush.wash(UMBER, [-11,-23, 10,-25, 14,-15, 6,-12, 1,-10, -12,-14], RUST)
	brush.wash(BRONZE, [-10,-19, 2,-15, 12,-20, 13,-18, 2,-13, -11,-17], GOLD)
	brush.wash(UMBER, [-15,-40, 13,-42, 16,-33, 9,-24, 1,-21, -12,-25, -16,-34], CINNABAR)
	brush.wash(RUST, [-14,-40, -9,-44, 3,-39, 0,-32, -8,-34], GOLD)
	brush.wash(INDIGO, [-12,-35, 2,-30, 12,-35, 8,-26, 2,-24, -8,-28], UMBER)
	brush.wash(BRONZE, [-12,-35, -1,-30, 2,-27, 10,-33, 9,-30, 2,-24, -3,-28, -11,-31], GOLD)
	brush.wash(PINE, [-12,-24, -1,-23, 10,-25, 11,-21, 1,-18, -12,-21], JADE)
	brush.wash(GOLD, [-5,-22, 1,-27, 7,-22, 1,-16], LIGHT)
	brush.wash(PINE, [-2,-22, 1,-25, 4,-22, 1,-19], CELADON)
	brush.wash(INDIGO, [-3,-16, 1,-18, 5,-16, 7,-9, 2,-4, -4,-8], PINE)
	brush.wash(JADE, [-2,-15, 1,-17, 3,-15, 2,-6], CELADON)
	_cuirass = brush.finish()

	brush.wash(INK, [-7,-7, -4,-12, 2,-11, 7,-7, 8,-1, 6,3, 7,8, 2,12, -4,11, -7,7, -6,1])
	brush.wash(UMBER, [-6,-6, -3,-10, 2,-10, 6,-6, 6,-2, -4,1], CINNABAR)
	brush.wash(BRONZE, [-5,-8, -2,-11, 3,-10, 7,-5, 2,-7, -2,-7], LIGHT)
	brush.wash(RUST, [-5,-4, -1,-6, 4,-4, 4,-2, -3,0], CINNABAR)
	brush.wash(GOLD, [-3,-4, 1,-6, 2,-3, 0,-1], LIGHT)
	brush.wash(UMBER, [-5,-1, 6,-3, 5,4, -4,6], BRONZE)
	brush.wash(BRONZE, [-6,0, 7,-3, 6,0, -5,3], LIGHT)
	brush.wash(INDIGO, [-5,4, 4,2, 6,7, 2,10, -3,9, -5,7], PINE)
	brush.wash(BRONZE, [-5,5, -2,4, -2,9, -5,7], GOLD)
	brush.wash(BRONZE, [-1,4, 2,3, 2,9, -1,9], GOLD)
	brush.wash(BRONZE, [3,3, 5,4, 6,7, 3,9], LIGHT)
	_bracer = brush.finish()

	brush.wash(INK, [-14,-8, -19,-15, -19,-22, -15,-16, -8,-13, -3,-15, 2,-13, 7,-14, 11,-12, 16,-17, 18,-22, 19,-14, 17,-8, 13,-5, 17,-3, 14,2, 15,8, 9,7, 6,12, 1,15, -8,12, -15,13, -12,6, -18,8, -15,1, -20,-4])
	brush.wash(UMBER, [-3,-11, -8,-6, -13,-8, -18,-15, -19,-22, -14,-15, -9,-12], GOLD)
	brush.wash(BRONZE, [-19,-22, -15,-16, -9,-13, -4,-12, -7,-10, -13,-12, -17,-16], LIGHT)
	brush.wash(UMBER, [8,-10, 13,-13, 18,-22, 18,-14, 16,-9, 11,-6], GOLD)
	brush.wash(GOLD, [10,-10, 15,-15, 18,-22, 17,-15, 13,-9], LIGHT)
	brush.wash(UMBER, [-14,-6, -10,-12, -4,-14, -1,-9, 6,-12, 9,-7, 4,6, -6,11, -13,11, -9,3, -17,6, -13,0, -18,-3], CINNABAR)
	brush.wash(RUST, [-17,-4, -12,-5, -8,-10, -5,-6, -10,-2], GOLD)
	brush.wash(CINNABAR, [-15,4, -9,-3, -7,1, -11,3], GOLD)
	brush.wash(RUST, [-11,10, -7,5, -3,4, -4,8], CINNABAR)
	brush.wash(UMBER, [-9,-6, -4,-12, 1,-11, 6,-14, 11,-9, 14,-2, 12,5, 7,10, 0,10, -7,5], CINNABAR)
	brush.wash(BRONZE, [-5,-9, 0,-10, 6,-14, 10,-10, 6,-9, 4,-4], GOLD)
	brush.wash(INK, [-8,-4, -2,-5, 4,-2, 10,-6, 15,-5, 12,0, 9,3, 6,2, 3,4, -4,2])
	brush.wash(GOLD, [-5,-2, 2,-1, 2,2, -2,1], LIGHT)
	brush.wash(GOLD, [7,-1, 12,-3, 10,0, 7,1], LIGHT)
	brush.wash(BRONZE, [-10,-8, -5,-6, 0,-6, 4,-2, 0,-3, -6,-4], LIGHT)
	brush.wash(GOLD, [5,-3, 9,-8, 16,-7, 10,-5], LIGHT)
	brush.wash(CINNABAR, [4,-4, 8,2, 5,4, 2,2], GOLD)
	brush.wash(INK, [-4,4, 4,6, 11,3, 8,8, 4,10, -1,8])
	brush.wash(GOLD, [-3,3, 1,5, 1,10, -2,7], MOON)
	brush.wash(GOLD, [8,5, 11,3, 10,7, 8,9], MOON)
	brush.wash(PINE, [-7,7, 3,10, 8,8, 5,14, -1,17, 0,13, -6,12], JADE)
	brush.wash(JADE, [-2,10, 3,11, 6,10, 2,15], CELADON)
	_horned_mask = brush.finish()

var sink = preload("res://render_sink.gd").new()
