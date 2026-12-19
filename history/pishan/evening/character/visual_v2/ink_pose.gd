extends Sprite2D
## Transparent painted poses in the same authored sole coordinates as the animation rig.
const DIRECTORY := "res://assets/hero_actions_v2/ink12/"
const CONTACT := Vector2(256.0,480.0)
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
var closeup:=false
# One stride per two planted feet, calibrated from the sole travel in the cels.
var painted_phase:=0.0
const SPRINT_DISTANCE:=137.327
const WALK_DISTANCE:=98.0
func advance_painted_stride(state:StringName,previous:StringName,distance:float,dt:float)->void:
	if state!=&"run" and state!=&"walk":
		if state==&"idle":painted_phase=0.0
		return
	if previous!=&"run" and previous!=&"walk":
		painted_phase=0.0
	var step:=SPRINT_DISTANCE if state==&"run" else WALK_DISTANCE
	# At a dash keep the action legible, never cycle back to a step just shown.
	painted_phase=fposmod(painted_phase+minf(distance/step,dt*3.5),1.0)

static func fetch(kind:String,i:int)->Texture2D:
	var key:=kind+"_"+str(i)
	if not bank.has(key):
		var path:=DIRECTORY+key+".png"
		if kind=="stride":
			path="res://assets/hero_actions_v2/portrait/walk/frame_%02d.png" % i
		bank[key]=load(path) if ResourceLoader.exists(path) else null
	return bank[key]

func prepare(actor:Node2D)->void:
	rig=actor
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
	# A live arrow owns the projectile. Skip the sheet's flying arrow on release.
	draw_sample=5 if releasing else (0 if q<0.036 else (1 if q<0.091 else (2 if q<0.46 else 3)))
	if angle_slot!=0 and fetch(slope,0)!=null:
		draw_kind=slope
		draw_sample=1 if releasing and fetch(slope,1)!=null else 0
	sync_pose()

func update(dt:float)->void:
	if release:release_clock+=dt
	sync_pose()

func sync_pose()->void:
	var clip:String=rig.sprite.animation
	var frame:int=rig.sprite.frame
	var kind:=""
	var idx:=0
	var lift:=0.0
	if clip=="hurt":
		reset()
		kind="hurt"
		idx=frame
	elif (drawing or release) and not draw_kind.is_empty():
		kind=draw_kind
		idx=draw_sample
	elif clip=="idle":
		kind="rest"
		idx=REST[int(rig._time/0.27)%6]
	elif clip=="jump":
		kind="flight"
		idx=AIR[clampi(frame,0,15)]
		if frame==15:kind="rest"
	elif clip=="run" or clip=="walk":
		if rig.motion_state==&"walk":
			kind="stride"
			idx=(floori(painted_phase*16.)+2)%16
		else:
			kind="sprint"
			idx=(floori(painted_phase*16.)+4)%16
	elif clip=="sword":
		kind="sword"
		var elapsed:float=rig._action_time
		if rig.traversal_motor!=null:elapsed=0.36-rig.traversal_motor.swing
		idx=SWORD[clampi(int(elapsed/0.062),0,5)]
	elif clip=="shoot" and rig.traversal_motor!=null and rig.traversal_motor.tether>=0:
		kind=""
	elif clip=="shoot":
		kind="bow"
		idx=5
	elif clip in ["axe","wall","crawl"]:
		kind=clip
		idx=frame
	var tex:=fetch(kind,idx) if kind!="" else null
	visible=tex!=null
	rig.sprite.self_modulate.a=0.0 if visible else 1.0
	if not visible:
		painting=""
		sample=-1
		return
	painting=kind
	sample=idx
	texture=tex
	scale=Vector2.ONE*float(WEIGHTS.get(kind,1.0))
	position=-rig.sprite.position-Vector2(0,lift)

