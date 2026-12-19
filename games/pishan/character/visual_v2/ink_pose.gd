extends Sprite2D
## Transparent painted poses in the same authored sole coordinates as the animation rig.
const DIRECTORY := "res://assets/hero_actions_v2/ink12/"
const CONTACT := Vector2(256.0,480.0)
const SoleProfile := preload("res://character/visual_v2/sole_profile.gd")
const AIR := [0,1,1,2,2,3,4,4,5,5,6,7,8,8,0,0]
const REST := [0,1,2,3,2,1]
const SWORD := [0,3,2,4,1,5]
const WEIGHTS := {"sword": 1.376, "bow": 1.419, "axe": 1.17697, "up45": 1.103705, "up75": 1.245035, "down45": 1.0, "down75": 1.0}
static var bank:Dictionary={}
var rig:Node2D
var painting:=""
var sample:=-1
var drawing:=false
var release:=false
var release_clock:=0.0
var draw_kind:=""
var draw_sample:=0
var angle_slot:=0
# Arrow rest and nock of the drawn arrow in the left-facing 512 px paintings.
const BOW_MARKS := {
	"bow": [Vector2(150,254), Vector2(268,254)],
	"up45": [Vector2(195,75), Vector2(297,167)],
	"up75": [Vector2(260,95), Vector2(293,201)],
	"down45": [Vector2(147,262), Vector2(239,163)],
	"down75": [Vector2(162,324), Vector2(190,229)],
}
var closeup:=false
# One stride per two planted feet, calibrated from the sole travel in the cels.
var painted_phase:=0.0
# Lower the torso over planted feet, then transfer weight to knee and palms.
# A tap reverses from the current pose. Movement and collision never wait for a cel.
const STOOP_ORIGINS := [Vector2(356,612),Vector2(313,608),Vector2(329,518),Vector2(316,514)]
const STOOP_SCALE: Array[float] = [0.718,0.790,0.857,0.877]
var stoop:=0.0
var _low_ground:=Vector2.ZERO
var _low_facing:=1

func set_low_ground(contact:Vector2,facing:int,dt:float)->void:
	# Smooth the world angle before mirroring. A turn must not reverse the slope.
	_low_ground=contact if stoop<=0.0 else _low_ground.lerp(contact,1.0-exp(-dt*72.0))
	_low_facing=facing

func settle_low(dt:float)->void:
	var clip:StringName=rig.sprite.animation
	if clip==&"crawl":
		stoop=minf(1.0,stoop+dt*7.5)
	elif clip in [&"idle",&"walk",&"run"]:
		stoop=maxf(0.0,stoop-dt*(10.0 if clip==&"idle" else 13.0))
	else:
		# Do not replay the crouch on top of hits, ledges or airborne poses.
		stoop=0.0
# Each cel is registered at the belt, not at the tips of the dangling feet.
# Grip coordinates are in the unmirrored 627 px cells. The transform carries
# them to the correct side even when facing changes at the ring.
const LINE_BELT := [Vector2(313,325),Vector2(279,325),Vector2(324,296),Vector2(291,279)]
const LINE_HAND := [Vector2(117,82),Vector2(88,83),Vector2(163,94),Vector2(67,100)]
const LINE_SCALE := 0.673
var line_frame := -1
var line_start := 0.0
var line_free := 0.0
var line_ring := -1
var carry_arc := false

func track_line(m, dt:float)->void:
	if m == null:
		line_frame = -1
		carry_arc = false
		return
	if (m.swing<=0.0 and m.heavy<=0.0) or m.event in ["axe","sword"]:
		carry_arc = false
	if m.tether >= 0:
		carry_arc = m.swing>0.0 or m.heavy>0.0
		var distance:float = m.pos.distance_to(m.target)
		if line_ring != m.tether:
			line_ring = m.tether
			line_start = maxf(distance,1.0)
		var remaining := distance/line_start
		line_frame = 0 if remaining>0.76 else (1 if remaining>0.36 else 2)
		line_free = 0.0
		return
	if line_ring >= 0 and m.event == "cast":
		line_free = 0.084
	line_ring = -1
	if m.floor_id>=0 or ((m.swing>0 or m.heavy>0) and not carry_arc) or m.dash>0 or m.plunge or m.event=="jump":
		line_free = 0.0
	line_frame = 3 if line_free>0 else -1
	line_free = maxf(0.0,line_free-dt)

func line_grip()->Vector2:
	return to_global(offset + LINE_HAND[sample])

const SPRINT_DISTANCE:=137.327
# Two complete steps from frames 94..126, registered on the supporting shoe.
# The source advances unevenly, especially where weight changes at mark 188.
# Keep the 342 px reference separate from the 0.8x raster and world scales.
const WALK_MARKS := [0,6,16,32,40,48,66,74,84,102,109,118,136,142,148,162,168,174,
	188,196,204,220,228,234,250,256,264,280,288,298,316,322,328]
const WALK_SPAN := 342.0
const WALK_SCALE := 0.8
const WALK_DISTANCE := WALK_SPAN * WALK_SCALE * 72.0 / 410.0
var _jog := false
var _stride_offset := 0.0
var _walk_lean := 0.0
var _footing := Vector3.ZERO
var _toe_adjustment := Vector2.ZERO
var _foot_mirror := 1
var _heel_offset := 0.0
var _prior_heel := 0.0
var _max_drop := 0.0
var _follow_floor := false
var _legs := preload("res://character/visual_v2/run_footwork.gd").new()
var _run_hip := Vector2.ZERO

func set_footing(surface:Vector3, face:int, dt:float, toe_adjustment:=Vector2.ZERO)->void:
	# Snapshot the last rendered height once per physics tick. Repainting
	# after a weapon update must never advance this a second time.
	_prior_heel = _heel_offset
	_max_drop = 120.0*dt if _follow_floor else INF
	_footing = surface
	_toe_adjustment = toe_adjustment
	_foot_mirror = -face
	# Keep the shoulders in one rigid frame. Only the grade, never the
	# current support foot, sets the weight of the runner over the track.
	var angle:=atan(clampf(0.5*(surface.x+surface.z),-0.72,0.72))
	var shift:=Vector2(42.0*sin(angle),surface.y/float(rig.WORLD_SCALE)+130.0*(1.0-cos(angle)))
	# Deep steps move the planted foot more than the pelvis. Preserve
	# room for a bent knee during the next stride over the crest.
	shift.y=minf(shift.y,72.0)
	_run_hip=_run_hip.move_toward(shift,660.0*dt) if painting=="sprint" else shift
	if dt <= 0.0:
		_follow_floor = false
		_heel_offset = 0.0
		_run_hip=Vector2.ZERO

func _planted_cel() -> int:
	var at := painted_phase * WALK_SPAN
	var idx := maxi(0, WALK_MARKS.bsearch(at, false)-1)
	var next := float(WALK_MARKS[idx+1]) if idx+1<WALK_MARKS.size() else WALK_SPAN
	var residual := at - float(WALK_MARKS[idx])
	if residual>next-at:
		idx = (idx+1)%WALK_MARKS.size()
		residual = at-next
	# Counter root travel between drawings. The parent flips the offset with the feet.
	_stride_offset = residual*WALK_SCALE - _walk_lean
	return idx

func advance_painted_stride(state:StringName,previous:StringName,distance:float,dt:float,speed:float)->void:
	if state!=&"run" and state!=&"walk":
		_jog=false
		if state==&"idle":painted_phase=0.0
		return
	if previous!=&"run" and previous!=&"walk":
		painted_phase=0.0
		_jog=false
	# At a strong stick deflection use the long running stride. Keep hysteresis
	# in the art alone, without changing the controller or the locomotion rig.
	# Choose the gait from horizontal intent, but advance the feet by the
	# actual distance travelled. A downhill slope must not start a run.
	_jog=state==&"run" or speed>=(142.0 if _jog else 162.0)
	_walk_lean=lerpf(4.0,12.0,smoothstep(16.0,145.0,speed))
	var step:=SPRINT_DISTANCE if _jog else WALK_DISTANCE
	# At a dash keep the action legible, never cycle back to a step just shown.
	painted_phase=fposmod(painted_phase+minf(distance/step,dt*3.5),1.0)

static func fetch(kind:String,i:int)->Texture2D:
	var key:=kind+"_"+str(i)
	if not bank.has(key):
		var path:=DIRECTORY+key+".png"
		bank[key]=load(path) if ResourceLoader.exists(path) else null
		if key=="bow_4" and bank[key]!=null:
			# The loose arrow ends at x=134, the bow begins at 143. Keep the sole origin.
			var body:=AtlasTexture.new()
			body.atlas=bank[key]
			body.region=Rect2(139,0,373,512)
			body.margin=Rect2(139,0,139,0)
			bank[key]=body
	return bank[key]

func release_nock(aim:Vector2)->Vector2:
	var marks:Array=BOW_MARKS[painting]
	var rest:=to_global(offset+marks[0])
	var nock:=to_global(offset+marks[1])
	return rest-aim*rest.distance_to(nock)

func prepare(actor:Node2D)->void:
	rig=actor
	_legs.name = "SlopeLegs"
	_legs.visible = false
	add_child(_legs)
	centered=false
	offset=-CONTACT
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material=rig.sprite.material
	visible=false

func reset()->void:
	drawing=false
	release=false
	release_clock=0
	angle_slot=0
	draw_kind=""

func set_bow(aim:Vector2,q:float,active:bool,releasing:bool)->void:
	if line_ring >= 0:
		active = false
		releasing = false
	if not active and not releasing:
		if not drawing and not release:return
		reset()
		sync_pose()
		return
	if rig.sprite.animation==&"hurt" or rig.sprite.animation==&"axe" or rig.sprite.animation==&"sword":
		reset()
		sync_pose()
		return
	if releasing and not release:release_clock=0
	release=releasing
	drawing=active
	var tilt:=rad_to_deg(atan2(aim.y,absf(aim.x)))
	var a:=absf(tilt)
	if a>=(58.0 if angle_slot==75 else 61.0):angle_slot=75
	elif a>=(19.5 if angle_slot!=0 else 23.0):angle_slot=45
	else:angle_slot=0
	var slope:=("up" if tilt<0.0 else "down")+str(angle_slot)
	draw_kind="bow"
	# Even a tap can release immediately. Raise the bow before lowering it in recovery.
	draw_sample=2 if q<0.46 else 3
	if releasing:
		draw_sample=4 if release_clock<0.09 and fetch("bow",4)!=null else 5
	if angle_slot!=0 and fetch(slope,0)!=null:
		draw_kind=slope
		draw_sample=1 if releasing and fetch(slope,1)!=null else 0
	sync_pose()

func update(dt:float)->void:
	if release:release_clock+=dt
	settle_low(dt)
	sync_pose()

func sync_pose()->void:
	rotation=0.0
	_follow_floor=false
	_heel_offset=0.0
	var clip:String=rig.sprite.animation
	var frame:int=rig.sprite.frame
	var kind:=""
	var idx:=0
	var lift:=0.0
	if clip=="hurt":
		reset()
		kind="hurt"
		idx=frame
	elif line_frame>=0 and line_frame<3:
		kind="line"
		idx=line_frame
	elif (drawing or release) and not draw_kind.is_empty():
		kind=draw_kind
		idx=draw_sample
	elif line_frame==3 and clip=="jump":
		kind="line"
		idx=3
	elif stoop>0.0001 and stoop<0.9999 and clip in ["idle","walk","run","crawl"]:
		kind="stoop"
		idx=clampi(floori(stoop*4.0-0.001),0,3)
	elif clip=="idle":
		kind="rest"
		idx=REST[int(rig._time/0.27)%6]
	elif clip=="jump":
		kind="flight"
		idx=AIR[clampi(frame,0,15)]
		if frame==15:kind="rest"
	elif clip=="run" or clip=="walk":
		if rig.motion_state==&"walk" and not _jog:
			kind="stride"
			idx=_planted_cel()
		else:
			kind="sprint"
			idx=(floori(painted_phase*16.)+4)%16
	elif clip=="sword":
		kind="sword"
		var elapsed:float=rig._action_time
		if rig.traversal_motor!=null:elapsed=0.36-rig.traversal_motor.swing
		idx=SWORD[clampi(int(elapsed/0.062),0,5)]
	elif clip=="shoot":
		kind="bow"
		idx=5
	elif clip in ["axe","wall","crawl"]:
		kind=clip
		idx=frame
	var tex:=fetch(kind,idx) if kind!="" else null
	visible=tex!=null
	var follow_run:=visible and kind=="sprint" and (_footing!=Vector3.ZERO or _run_hip!=Vector2.ZERO)
	if _legs.visible and not follow_run:
		_legs.visible=false
		self_modulate.a=1.0
	rig.sprite.self_modulate.a=0.0 if visible else 1.0
	if not visible:
		painting=""
		sample=-1
		return
	painting=kind
	sample=idx
	texture=tex
	if kind=="line":
		scale=Vector2.ONE*LINE_SCALE
		offset=-LINE_BELT[idx] - Vector2(0,189.0/LINE_SCALE)
	elif kind=="stride":
		offset=-CONTACT+Vector2(_stride_offset,0)
		scale=Vector2.ONE
	elif kind=="crawl":
		scale=Vector2.ONE
		# Counter the distance travelled while holding the current cel.
		# The parent mirrors this correction and the painted body together.
		var within:float=rig.locomotion_phase*304.0-float(rig.CRAWL_MARKS[idx])
		offset=Vector2(-320.0+24.8+within,-480.0)
	elif kind=="stoop":
		scale=Vector2.ONE*STOOP_SCALE[idx]
		offset=-STOOP_ORIGINS[idx]
	else:
		offset=-CONTACT
		scale=Vector2.ONE*float(WEIGHTS.get(kind,1.0))
	position=-rig.sprite.position-Vector2(0,lift)
	if kind=="stride" or (kind=="rest" and clip=="idle"):
		var unit := Vector2(_foot_mirror,1) * float(rig.WORLD_SCALE)
		var target := SoleProfile.height(kind,idx,offset.x+CONTACT.x,_footing,unit)
		# Limit only the downward jump as a toe lifts. The next planted shoe
		# must be allowed to come up immediately when the ground rises.
		_heel_offset = minf(target,_prior_heel+_max_drop) if _footing!=Vector3.ZERO else 0.0
		_follow_floor = true
		position.y += _heel_offset/rig.WORLD_SCALE
	elif follow_run:
		var hip:=_run_hip*Vector2(_foot_mirror,1)
		position+=hip
		var stance:=_footing
		if idx%8<2:
			stance.x+=_toe_adjustment.x
			stance.z+=_toe_adjustment.y
		_legs.configure(texture,idx,stance,_foot_mirror,rig.WORLD_SCALE,hip)
		self_modulate.a=0.0
	elif kind=="crawl" or kind=="stoop":
		# Full contact by the first planted palm. Leave every other painting upright.
		var weight:=smoothstep(0.0,0.62,stoop)
		rotation=-_low_facing*_low_ground.x*weight
		position.y+=_low_ground.y*weight/rig.WORLD_SCALE

