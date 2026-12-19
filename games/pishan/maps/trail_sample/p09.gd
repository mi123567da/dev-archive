extends Node2D
## Only covers the isolated foothill stretch. The named source textures are
## independent in-game production plates, never art-direction screenshots.
const SKY = preload("res://assets/map/huashan-hd/mountain-sky.png")
const FAR = preload("res://assets/map/huashan-hd/mountain-far-bg.png")
const MID = preload("res://assets/map/huashan-hd/mountain-mid-bg.png")
const MIST = preload("res://assets/map/foothill-courtyard/silver-mist.png")
const MOON := Vector2(1096.0/1536.0,190.0/1024.0)
const MOON_FRAME := Vector2(0.693,0.225)
const GRADING := """
shader_type canvas_item;
render_mode unshaded;
uniform int plane;
uniform float day;
uniform vec2 disk;
varying vec4 paint;
void vertex(){ paint=COLOR; }
void fragment(){
	vec4 texel = texture(TEXTURE,UV);
	vec3 c=texel.rgb;
	float a=texel.a;
	float h=SCREEN_UV.y;
	float channel=smoothstep(0.37,0.60,h)*(1.0-smoothstep(0.72,0.93,h));
	if (plane<2) {
		float r=length((UV-disk)*vec2(1.5,1.));
		float mask=1.0-smoothstep(0.068,0.119,r);
		if (plane==0) {
			// Fill the moving light's footprint with the adjacent cloud field.
			vec3 blue=texture(TEXTURE,vec2(1.13-UV.x,UV.y)).rgb;
			c=mix(c,blue,mask);
			vec3 morning=mix(vec3(.32,.54,.74),vec3(.99,.80,.59),smoothstep(.03,.65,h));
			morning+=vec3(.20,.15,.09)*smoothstep(.17,.74,c.g);
			c=mix(c,morning,day);
		} else {
			a*=mask;
			c=mix(c,mix(vec3(1.,.75,.45),vec3(1.,.987,.836),smoothstep(.48,.98,c.b)),day);
		}
	} else if (plane<4) {
		float gray=dot(c,vec3(.27,.54,.19));
		vec3 blue=mix(c,vec3(gray*.81,gray*.98,gray*1.13),.22);
		vec3 warm=mix(vec3(.055,.17,.245),vec3(1.,.906,.725),smoothstep(.02,.97,gray));
		c=mix(blue,warm,day);
		vec3 haze=mix(vec3(.455,.644,.801),vec3(.87,.825,.68),day);
		float valley=plane==2?.12:.045;
		c=mix(c,haze,valley+channel*(plane==2?.24:.18));
	} else {
		c=mix(c*vec3(.77,.89,1.),vec3(1.,.945,.782),day);
		a*=.49;
	}
	COLOR=vec4(c,a)*paint;
}
"""
var sheets: Array[Sprite2D]=[]
var grade:=Shader.new()
var scenery_mode:=0
var day:=false
var low_fx:=false
var moon_center:=Vector2.ZERO
var moon_radius:=0.0
var margin:=Vector2.ZERO
var old_lids: Array[Polygon2D]=[]
var world: Node2D
var original_cover:=true

func configure(map: Node2D) -> void:
	name="P09_Valley"
	world=map
	map.add_child(self)
	grade.code=GRADING
	for node in map.get_children():
		if node is Polygon2D and str(node.name).begins_with("CentralFlanks"): old_lids.append(node)
	for node in map.central_split.get_children():
		if node is Polygon2D: old_lids.append(node)
	for i in 5:
		var plate:=Sprite2D.new()
		plate.name=["Sky","Moon","Far","Mid","Veil"][i]
		plate.texture=[SKY,SKY,FAR,MID,MIST][i]
		plate.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
		plate.texture_repeat=CanvasItem.TEXTURE_REPEAT_DISABLED
		plate.z_index=[-139,-139,-53,-52,-51][i]
		var mat:=ShaderMaterial.new()
		mat.shader=grade
		mat.set_shader_parameter("plane",i)
		mat.set_shader_parameter("disk",MOON)
		plate.material=mat
		sheets.append(plate)
		add_child(plate)
	set_light("--morning" in OS.get_cmdline_user_args())
	set_low("--low" in OS.get_cmdline_user_args())

func set_light(value: bool) -> void:
	day=value
	for plate in sheets:
		plate.material.set_shader_parameter("day",1.0 if day else 0.0)

func set_low(value: bool) -> void:
	low_fx=value
	sheets[4].visible=not value and scenery_mode==0

func frame(center: Vector2, view: Vector2) -> void:
	var w:=0.0
	if world.active_region=="mountain":
		w=smoothstep(5050.0,5510.0,center.x)*(1.0-smoothstep(6760.0,7300.0,center.x))*smoothstep(3250.0,3500.0,center.y)
	world.hd_art.visible=true
	# Keep the district landscape as the only far and middle ridge. The
	# two complementary masks below paint exactly one moon at all heights.
	visible=world.active_region=="mountain"
	for k in [2,3]:
		sheets[k].visible=false
	world.central_split.seam.self_modulate.a=0.72*(1.0-smoothstep(.7,1.0,w))
	# Fog away only the high decorative projection seen from the valley;
	# do not touch the fissure's open state or its collision shapes.
	for lid in old_lids:
		lid.self_modulate.a=1.0-smoothstep(.7,1.0,w)
	if not visible: return
	modulate.a=1.0
	sheets[4].modulate.a=w
	var travel:Vector2=(center-Vector2(6060,3820))*[1.0,0.34,0.0][scenery_mode]
	var width:=maxf(view.x*1.165,view.y*2.015)
	var sky_size:=Vector2(width,width*2.0/3.0)
	moon_center=center+view*(MOON_FRAME-Vector2(0.5,0.5))
	moon_radius=sky_size.y*68.0/1024.0
	var delta:=moon_center-center-(MOON-Vector2(0.5,0.5))*sky_size
	margin=Vector2(1e5,1e5)
	_place(0,center,view,sky_size,delta)
	_place(1,center,view,sky_size,delta)
	_place(2,center,view,sky_size*1.056,Vector2(-56,41)-travel*Vector2(0.044,0.023))
	_place(3,center,view,sky_size*1.139,Vector2(-43,97)-travel*Vector2(0.121,0.053))
	sheets[3].modulate=Color(0.805,0.92,1.0,0.76)
	sheets[4].position=center+Vector2(-14,86)-travel*Vector2(0.192,0.052)
	sheets[4].scale=Vector2(view.x*1.51,view.y*.526)/MIST.get_size()

func _place(index: int, center: Vector2, view: Vector2, size: Vector2, offset: Vector2) -> void:
	var edge: Vector2=(size-view)*0.5
	var available:=edge-Vector2(4,4)
	offset=offset.clamp(-available,available)
	var plate:=sheets[index]
	plate.position=center+offset
	plate.scale=size/plate.texture.get_size()
	margin=margin.min(edge-offset.abs())

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo and visible) or world.session_paused: return
	match event.keycode:
		KEY_F6: set_light(not day)
		KEY_F7: set_low(not low_fx)
		_: return
	get_viewport().set_input_as_handled()
