extends Node2D
## Articulated stance for the two painted running steps. The hip and carried
## axe stay in the actor's rigid frame. The ankle frame follows the tangent
## under the shoes. Authored lift on the two airborne cels is preserved.
const BASE := Vector2(256.0,480.0)
# Hip, knee and boot in the eight source drawings, paired by phase.
# The receiving leg swaps every half-cycle.
const HIP := [Vector2(270,269),Vector2(252,267),Vector2(250,280),Vector2(260,281)]
const KNEE := [Vector2(321,376),Vector2(208,356),Vector2(222,377),Vector2(255,391)]
const ANKLE := [Vector2(373,434),Vector2(171,438),Vector2(208,455),Vector2(278,455)]
# Horizontal centre of the lowest part of each boot, in the original cel.
const TOE := [364.0,177.0,201.0,268.0]
const ROWS := [0,228,244,260,276,292,308,324,340,356,372,388,404,420,432,460,488,512]
# All 16 cels are transparent outside columns 126..441. Keep a filtering
# margin, but don't weight a non-existent foot out to the image border.
const COLS := [112,132,154,176,198,220,242,264,286,308,330,352,374,396,418,440,450]
static var points := PackedVector2Array()
static var uvs := PackedVector2Array()
static var triangles := PackedInt32Array()
var _sheet:Texture2D
var _ankle := Transform2D.IDENTITY
var _knee := Vector2.ZERO
var _flex := Vector2.ZERO
var _vertices := PackedVector2Array()
var _roundness := 0.28

func _ready()->void:
	use_parent_material=true
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if points.is_empty():
		for y in ROWS:
			for x in COLS:
				var point:=Vector2(x,y)
				points.append(point)
				uvs.append(point/512.0)
				if x==COLS[0] or y==0: continue
				var i:=points.size()-1
				var j:=i-COLS.size()
				triangles.append_array(PackedInt32Array([j-1,j,i,j-1,i,i-1]))
	_vertices.resize(points.size())

func _weight(y:float)->float:
	var t:=clampf((y-244.0)/188.0,0.0,1.0)
	return lerpf(t,t*t*(3.0-2.0*t),_roundness)

func _bend(phase:int)->void:
	var hip:Vector2=HIP[phase]-BASE
	var knee:Vector2=KNEE[phase]-BASE
	var boot:Vector2=ANKLE[phase]-BASE
	var target:=_ankle*boot
	# Solve the bent knee on the same side of the shin as the original.
	# The drawings are foreshortened. Limit the correction near extension
	# so a change of support never pulls the loose hem into the other leg.
	var d:=maxf(1.0,target.distance_to(hip))
	var femur:=hip.distance_squared_to(knee)
	var shin:=knee.distance_squared_to(boot)
	var along:=(femur-shin+d*d)/(2.0*d)
	var side:=sqrt(maxf(0.0,femur-along*along))
	var axis:=(target-hip)/d
	var pole:=Vector2(-axis.y,axis.x)*signf((boot-hip).cross(knee-hip))
	var solved:=hip+axis*along+pole*side
	_knee=knee
	_flex=(solved-knee.lerp(_ankle*knee,_weight(knee.y+BASE.y))).limit_length(16.0)

func configure(sheet:Texture2D,cel:int,plane:Vector3,mirror:int,scale_unit:float,hip_shift:Vector2)->void:
	_sheet=sheet
	var phase:=(cel%8)>>1
	var reach:float=(TOE[phase]-BASE.x)*mirror*scale_unit
	# A leading foot may already be on a level landing while the trailing
	# one is still on the incline. Weight the tangent at the supporting shoe.
	var across:=clampf(0.5+reach/16.0,0.0,1.0)
	if phase==1: across=0.5
	# At a convex break, the hip may still be following the lower tread.
	# Limit the angular reach to the remaining vertical space under the
	# knee. On continuous surfaces this allows the full walkable angle.
	var below:=plane.y/scale_unit-hip_shift.y
	var limit:=clampf((136.0+below)/135.0,0.35,1.28)
	var grade:=clampf(lerpf(plane.x,plane.z,across)*mirror,-limit,limit)
	var angle:=atan(grade)
	var steep:=smoothstep(0.45,0.82,absf(grade))
	_roundness=lerpf(0.28,0.04,steep)
	# Tuck the rear ankle closer on climbs and the receiving ankle on descents.
	var step:=-lerpf(28.0,12.0,steep)*sin(angle)
	var origin:=Vector2(step,plane.y/scale_unit+step*grade)
	_ankle=Transform2D(angle,origin-hip_shift)
	_bend(phase)
	visible=true
	queue_redraw()

func map_pixel(pixel:Vector2)->Vector2:
	var p:=pixel-BASE
	if pixel.y<=244.0: return p
	var aligned:=_ankle*p
	if pixel.y>=432.0: return aligned
	var t:=_weight(pixel.y)
	var radius:=Vector2(92.0,92.0 if p.y<_knee.y else 432.0-(_knee.y+BASE.y))
	var r:=((p-_knee)/radius).length_squared()
	var influence:=maxf(0.0,1.0-r)
	return p.lerp(aligned,t)+_flex*influence*influence

func _project()->void:
	for i in points.size():
		_vertices[i]=map_pixel(points[i])

func _draw()->void:
	if not visible or not is_instance_valid(_sheet): return
	_project()
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),triangles,_vertices,
		PackedColorArray([Color.WHITE]),uvs,PackedInt32Array(),PackedFloat32Array(),_sheet.get_rid())
