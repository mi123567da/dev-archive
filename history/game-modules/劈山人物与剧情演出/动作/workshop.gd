extends "res://workers_art.gd"
## Original side-view meshes are pose references. No scene, save or input dependencies.
## Right-handed local coordinates. Y increases downward. Index order stays HENG, LIANG, WORKER.
const FLOOR := 520.0
const CORE := Vector2(1071,443)
const DESK := Vector2(1202,472)
const EYE := Vector2(4.7,-7.83)
const GRIP := Vector2(0,2.6)
const HAMMER_EDGE := Vector2(-6.6,12.5)
const START := [855.0,910.0,795.0]
const END := [1102.0,1170.0,745.0]
const DIR := [1.0,1.0,-1.0]
const STEPS := [12,12,2]
const WAIT := [0.34,0.16,0.52]
const RUN := [2.35,2.35,0.52]
const FPS := 24
const LENGTH := {"lineup":72,"original":48,"rescue":72,"talk":96,"lamp":60,"bench":60,"forge":36}
var lips: ArrayMesh
var telemetry: Dictionary
var lamp_transform: Transform2D
var show_lamp := false

func _init() -> void:
	super()
	var mouth := Wash.new()
	mouth.fill(Color("582a23"), [-1.5,-0.3,1.1,-0.7,1.5,0.05,0.7,0.95,-0.7,0.75])
	mouth.fill(Color("ef9574"), [-0.9,0.4,0.5,0.23,0.9,0.68,-0.1,0.75])
	lips = mouth.bake()

func pair(a: Vector2) -> Array:
	return [snappedf(a.x,0.0001),snappedf(a.y,0.0001)]

func envelope(t: float,a: float,b: float,d: float,e: float) -> float:
	return smoothstep(a,b,t)*(1.0-smoothstep(d,e,t))

# Each planted foot occupies a fixed world point for one entire step. Only the
# opposite foot swings; do not interpolate shoe pixels or move a static actor.
func feet(c: Node2D, i: int, root: Transform2D, hip: Vector2, cycles: float, stride: float) -> void:
	var k := floori(cycles)
	var u := cycles-k
	for s: float in [-1.0,1.0]:
		var swing := (s < 0.0) == (k%2==0)
		var lift := sin(u*PI) if swing else 0.0
		var dx := stride*((-0.5+2.0*smoothstep(0,1,u)) if swing else 0.5)-stride*u
		var ankle := Vector2(dx,-4.0-10.0*lift)
		var socket := hip+Vector2(0.14*dx,0)
		var axis := ankle-socket
		var h := sqrt(maxf(0,484.0-axis.length_squared()*0.25))
		var knee := socket.lerp(ankle,0.5)+axis.orthogonal().normalized()*h
		var tint := FAR_TINT if s < 0.0 else Color.WHITE
		c.draw_mesh(_trousers[i],null,root*_bone(socket,knee),tint)
		c.draw_mesh(_gaiter,null,root*_bone(knee,ankle),tint)
		c.draw_mesh(_shoe,null,root*Transform2D(0.35*lift*(1.0-u),ankle),tint)
		var key := "far" if s < 0.0 else "near"
		telemetry[key]=pair(root*(ankle+Vector2(0,4)))
		telemetry[key+"_planted"]=lift < 0.0001

# Two-link planar arm. Shoulder -> elbow = 14, elbow -> fist centre = 14.6.
# Palm, lamp ring and hammer are derived from this solved endpoint.
func reach_arm(c: Node2D, i: int, root: Transform2D, body: Transform2D, goal: Vector2, angle: float, prop: String) -> void:
	var shoulder := body*Vector2(-4,-23)
	var wrist_goal := goal
	var rot := -0.45
	if prop == "bench":
		# Max projection of the real hand outline onto the vertical axis.
		var contact := Vector2(-1.4,6)
		for v: Vector2 in [Vector2(0.4,7),Vector2(2.1,6.2),Vector2(-2.5,4.8)]:
			if v.rotated(rot).y > contact.rotated(rot).y:
				contact=v
		wrist_goal=goal-(contact-GRIP).rotated(rot)
	var axis := wrist_goal-shoulder
	var length := clampf(axis.length(),0.61,28.59)
	var normal := axis.normalized()
	var base := (14.0*14.0-14.6*14.6+length*length)/(2.0*length)
	var elbow := shoulder+normal*base-normal.orthogonal()*sqrt(maxf(0,196.0-base*base))
	var grip := shoulder+normal*length
	var arm := Transform2D((elbow-shoulder).angle()-PI*0.5,shoulder)
	var lower := Transform2D((grip-elbow).angle()-PI*0.5,elbow)
	var hand := lower.translated_local(Vector2(0,12))
	if prop == "bench":
		hand=Transform2D(rot,grip-GRIP.rotated(rot))
	c.draw_mesh(_sleeves[i],null,root*arm)
	c.draw_mesh(_wrists[i],null,root*lower)
	var grip_world := root*(hand*GRIP)
	telemetry.grip=pair(grip_world)
	telemetry.reach_error=snappedf((root*wrist_goal).distance_to(grip_world),0.0001)
	if prop == "hammer":
		var tool := root*Transform2D(angle,grip)
		c.draw_mesh(_hammer,null,tool)
		telemetry.contact=pair(tool*HAMMER_EDGE)
		telemetry.socket=pair(tool.origin)
		var min_gap := INF
		for pt: Vector2 in [Vector2(-6.6,11),Vector2(-1,9.6),Vector2(3.6,10),Vector2(6.9,9.5),Vector2(7.8,11.3),Vector2(7.6,16),Vector2(4,16),Vector2(-1,15.2),Vector2(-6.6,14)]:
			min_gap=minf(min_gap, CORE.y-(tool*pt).y)
		if root.x.x<0.0:
			telemetry.gap=snappedf(min_gap,0.0001)
	elif prop == "bench":
		var tip := root*(hand*Vector2(-1.4,6))
		for v: Vector2 in [Vector2(0.4,7),Vector2(2.1,6.2),Vector2(-2.5,4.8)]:
			if (root*(hand*v)).y > tip.y:
				tip=root*(hand*v)
		telemetry.contact=pair(tip)
		telemetry.gap=snappedf(DESK.y-tip.y,0.0001)
	elif prop == "lamp":
		show_lamp=true
		lamp_transform=Transform2D(angle,grip_world)
		telemetry.socket=pair(lamp_transform.origin)
		telemetry.swing=snappedf(angle,0.0001)
	c.draw_mesh(_hands[i],null,root*hand)

func base_pose(i: int, clip: String, t: float, n: int) -> Dictionary:
	var phase := TAU*t*FPS/float(LENGTH[clip])
	var inhale := sin(phase+i*2.3)
	var pos: float = END[i]
	var face: float = DIR[i]
	var step := 0.0
	var stride := 15.0+i
	var released := 1.0
	var walk := 0.0
	var crouch := 0.0
	var lean: float = REST[i]+inhale*0.015
	var tilt := -0.04+inhale*0.025
	var lift := 0.0
	var strike := 0.0
	var recover := 0.0
	var speaking := 0.0
	if clip=="rescue":
		var p := clampf((t-WAIT[i])/RUN[i],0,1)
		step=p*STEPS[i]
		stride=absf(END[i]-START[i])/(STEPS[i]*BUILD[i].x)
		pos=lerpf(START[i],END[i],p)
		released=smoothstep(0.0,WAIT[i]+0.15,t)
		walk=envelope(p,0.0,0.07,0.91,1.0)
		crouch=lerpf((1.0-released)*3.5,4.1-2.35*absf(sin(step*PI)),walk)
		lean=lerpf(lerpf(BOW[i],REST[i],released),0.19+cos(step*PI)*0.026,walk)
		tilt=lerpf(0.24,-0.06,released)-0.035*sin(step*2.0*PI)
	elif clip=="lineup":
		pos=930.0+float(i)*98.0
		face=1.0
	elif clip=="talk":
		face=1.0 if i==0 else -1.0
		lift=envelope(n,4,12,30,42) if i==0 else envelope(n,46,56,75,88)
		speaking=lift*(0.14+0.86*absf(sin((n+2*i)*0.56)))
		lean+=lift*0.075
		crouch=1.3*(1-lift)*sin(phase*2.0)*sin(phase*2.0)
	elif clip=="lamp":
		pos=1415.0
		face=-1.0
		lift=envelope(n,4,22,38,55)
		lean=0.08+0.11*lift+inhale*0.012
		tilt=0.09-0.32*lift
		speaking=envelope(n,12,16,32,37)*absf(sin(n*0.51))
	elif clip=="bench":
		pos=1179.0
		face=1.0
		lift=envelope(n,3,19,39,56)
		lean=0.095+0.265*lift+inhale*0.016
		crouch=4.5*lift
		tilt=0.13+0.09*lift
	elif clip=="forge":
		pos=1110.0
		face=-1.0
		lift=smoothstep(2,12,n)
		strike=smoothstep(12,18,n)
		recover=smoothstep(20,34,n)
		lean=lerpf(lerpf(lerpf(0.1,-0.12,lift),0.16,strike),0.1,recover)
		crouch=lerpf(lerpf(2.0,0.0,lift),3.6,strike)-1.6*recover
		tilt=0.20-lean*0.78
	var hip := Vector2(0,-46.2+crouch)
	var root := Transform2D(Vector2(face*BUILD[i].x,0),Vector2(0,BUILD[i].y),Vector2(pos,FLOOR))
	var body := Transform2D(lean,hip)
	body.y*=1.0+inhale*0.011
	var head := body*Transform2D(tilt,Vector2(2,-29))
	return {"root":root,"body":body,"hip":hip,"head":head,"step":step,"stride":stride,
		"walk":walk,"released":released,"inhale":inhale,"lift":lift,"strike":strike,
		"recover":recover,"mouth":speaking}

# Solve a true head rotation about the neck. Cross-product error is evaluated
# against the OTHER actor's transformed pupil, not an arbitrary aim marker.
func look_at_partner(a: Dictionary,b: Dictionary) -> void:
	var root: Transform2D=a.root
	var head: Transform2D=a.head
	var mate: Transform2D=b.root*b.head
	var local_vector := root.affine_inverse()*(mate*EYE)-head.origin
	var target_angle := local_vector.angle()-asin(clampf(EYE.y/local_vector.length(),-1,1))
	a.head=Transform2D(target_angle,head.origin)

func actor(c: Node2D,i: int,clip: String,n: int,p: Dictionary) -> Dictionary:
	var rt: Transform2D=p.root
	var local: Transform2D=p.body
	var body := rt*local
	var head: Transform2D=rt*p.head
	telemetry={"id":i,"foot":pair(rt.origin),"eye":pair(head*EYE),"axis":pair(head.x.normalized()),"talk":snappedf(p.mouth,0.001)}
	c.draw_mesh(_shadow,null,Transform2D(0.0,rt.origin))
	feet(c,i,rt,p.hip,p.step,p.stride)
	var swing := cos(PI*p.step)
	_arm(c,i,body,false,p.released,p.walk,swing,p.inhale)
	c.draw_mesh(_coats[i],null,body)
	var rim := _back_light if (rt.origin.x-982.0)*rt.x.x>0.0 else _front_light
	c.draw_mesh(rim,null,body,Color(FIRE,0.48))
	c.draw_mesh(_heads[i],null,head)
	if p.mouth>0.1:
		var mouth := Transform2D(0.0,Vector2(5.4,-3.35))
		mouth.y*=p.mouth
		c.draw_mesh(lips,null,head*mouth)
	if clip=="forge":
		var goal := rt.affine_inverse()*CORE-HAMMER_EDGE.rotated(-PI*0.5)
		var start := Vector2(21,-78)
		var raised := Vector2(17,-84)
		var grip := start.lerp(raised,p.lift).lerp(goal,p.strike)
		grip.x+=0.65*sin(p.strike*PI)+1.25*sin(p.lift*PI)
		grip=grip.lerp(start,p.recover)
		grip.y-=1.1*sin(PI*p.recover)
		var angle := lerpf(lerpf(lerpf(-1.95,-2.97,p.lift),-PI*0.5,p.strike),-1.95,p.recover)
		reach_arm(c,i,rt,local,grip,angle,"hammer")
	elif clip=="lamp":
		var grip := Vector2(14,-54).lerp(Vector2(24,-75),p.lift)
		grip.x+=2.4*sin(p.lift*PI)
		var drag := 0.12*sin((n-5)*0.32)*sin(PI*n/LENGTH[clip])
		reach_arm(c,i,rt,local,grip,drag,"lamp")
	elif clip=="bench":
		var goal := rt.affine_inverse()*DESK
		var point := Vector2(14,-54).lerp(goal,p.lift)
		point.y-=4.2*sin(p.lift*PI)
		reach_arm(c,i,rt,local,point,0,"bench")
	elif clip=="talk":
		var goal := Vector2(11,-52).lerp(Vector2(21,-64),p.lift)
		goal.y-=1.8*p.mouth
		reach_arm(c,i,rt,local,goal,-0.35+0.24*p.lift,"hammer" if i==0 else "gesture")
	else:
		_arm(c,i,body,true,p.released,p.walk,swing,p.inhale)
	return telemetry

func sample(c: Node2D,clip: String,n: int) -> Array:
	var t := float(n)/FPS
	show_lamp=false
	var actors: Array=[]
	var active: Array=[0,1,2]
	match clip:
		"forge": active=[0]
		"bench": active=[2]
		"lamp": active=[1]
		"talk": active=[0,1]
	var poses := {}
	for i: int in active:
		poses[i]=base_pose(i,clip,t,n)
	if clip=="talk":
		for pass_id in 4:
			look_at_partner(poses[0],poses[1])
			look_at_partner(poses[1],poses[0])
	for i: int in active:
		actors.append(actor(c,i,clip,n,poses[i]))
	return actors
