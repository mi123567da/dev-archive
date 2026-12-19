extends Node2D
# Soles are (0,0). A viewport point is projected through the current camera on each physics tick.
const FULL := 1.0
var charge := 0.0
var drawing := false
var aim := Vector2.RIGHT
var cursor := Vector2.INF
var origin := Vector2(0,-56)
var radius := 33.0
var cooldown := 0.0
var release_time := 0.0
var pad := false
var _ignore := false
var _trigger_down := false
var _released := false
var _release_pad := false
var _release_pointer:=Vector2.INF
var _last_pointer:=Vector2.INF

static func speed(q:float)->float:
	return 820.0+1280.0*clampf(q,0.0,1.0)
static func gravity(q:float)->float:
	return 68.0+782.0*pow(1.0-clampf(q,0.0,1.0),1.45)
static func projected(v:Vector2,g:float,t:float)->Vector2:
	return v*t+Vector2.DOWN*(0.5*g*t*t)
static func along(a:Vector2,b:Vector2,center:Vector2,r:float)->bool:
	return Geometry2D.get_closest_point_to_segment(center,a,b).distance_squared_to(center)<=r*r

func _ready()->void:
	z_index=90
func _notification(what:int)->void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT or what==NOTIFICATION_DISABLED:
		cancel()
func observe(e:InputEvent)->void:
	if e is InputEventMouse:_last_pointer=e.position
	if e.is_action_pressed("shoot") and not _trigger_down:
		_trigger_down=true
		pad=e is InputEventJoypadButton
	if e.is_action_released("shoot") and _trigger_down and not Input.is_action_pressed("shoot"):
		_trigger_down=false
		if not _released:
			_released=true
			_release_pointer=_last_pointer
			_release_pad=pad
func cancel()->void:
	drawing=false
	charge=0
	_ignore=InputMap.has_action("shoot") and Input.is_action_pressed("shoot")
	_trigger_down=false
	_released=false
	pad=false
	_release_pointer=Vector2.INF
	release_time=0
	queue_redraw()
func muzzle()->Vector2:
	return origin+aim*radius
func update_draw(dt:float,active:bool,face:int,default_aim:=Vector2.ZERO)->Dictionary:
	var cooling:=cooldown>0.0
	cooldown=maxf(0.0,cooldown-dt)
	release_time=maxf(0.0,release_time-dt)
	if not active:
		cancel()
		return {}
	var down:=Input.is_action_pressed("shoot")
	var released:=_released and not cooling
	var start:=down or released or (not cooling and Input.is_action_just_pressed("shoot"))
	var screen:=_release_pointer if released else _last_pointer
	var use_pad:=_release_pad if released else pad
	_trigger_down=down
	_released=false
	if _ignore:
		if not down:_ignore=false
		return {}
	if start and not drawing and cooldown<=0.0:
		drawing=true
		charge=0.0
	if not drawing:return {}
	if not screen.is_finite():screen=get_viewport().get_mouse_position()
	var has_pointer:=not use_pad and get_viewport().get_visible_rect().has_point(screen) and (screen!=Vector2.ZERO or _last_pointer.is_finite())
	cursor=get_global_transform_with_canvas().affine_inverse()*screen if has_pointer else Vector2.INF
	var v:=cursor-origin if has_pointer else default_aim
	aim=v.normalized() if v.length()>1.0 else Vector2(float(face),0)
	queue_redraw()
	if down and not released:
		charge=minf(FULL,charge+dt)
		return {}
	var shot:={"start":muzzle(),"velocity":aim*speed(charge),"gravity":gravity(charge),"q":charge,"time":0.0}
	release_time=0.14
	cooldown=0.13
	drawing=false
	charge=0.0
	return shot
func _draw()->void:
	if not drawing:return
	var ink:=Color("10202cd9")
	var color:=Color("ffe08a") if charge>=0.999 else Color("fff1cc")
	var vel:=aim*speed(charge)
	for i in range(1,15):
		var point:=muzzle()+projected(vel,gravity(charge),float(i)*28.0/vel.length())
		draw_circle(point,2.35,Color(ink,1.0-i*.05),true,-1,true)
		draw_circle(point,1.4,Color(color,1.0-i*.05),true,-1,true)
	var at:=cursor if cursor.is_finite() else origin+aim*70.0
	draw_arc(at,11.0,0.0,TAU,44,ink,3,true)
	draw_arc(at,11.0,-PI/2,-PI/2+maxf(.01,charge)*TAU,44,color,2.2,true)
	for d:Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		draw_line(at+d*6.0,at+d*14.0,color,1.4,true)
	draw_circle(at,1.4,color,true,-1,true)

static func render_arrow(c:CanvasItem,a:Vector2,v:Vector2,weight:=1.0)->void:
	var u:=v.normalized()
	var n:=u.orthogonal()
	var back:=a-u*38.0*weight
	c.draw_line(back,a,Color("211419"),4.0*weight,true)
	c.draw_line(back,a,Color("ffde9e"),2.0*weight,true)
	c.draw_colored_polygon(PackedVector2Array([a+u*6.0*weight,a+(-u*5.0+n*4.0)*weight,a+(-u*5.0-n*4.0)*weight]),Color("fff8d1"))
	for signum in [-1.0,1.0]:
		c.draw_line(back+u*10.0*weight,back+n*float(signum)*4.0*weight,Color("fee8b1"),2.0*weight,true)
