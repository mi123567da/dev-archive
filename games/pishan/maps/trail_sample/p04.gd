extends Node2D
## The walkable edge always uses platform_points from the live 08 bodies.
## No collision polygons or drop-through flags are created or changed here.
const LIP = preload("res://assets/map/huashan-hd/path-strip.png")
const ROCK = preload("res://assets/map/huashan-hd/stone-fill.png")
const BRIDGE = preload("res://maps/trail_sample/trailcraft_0.png")
const UPPER := ["repair_flight_028","repair_landing_000","repair_flight_001","repair_landing_001","repair_flight_002"]
const LOWER := ["repair_flight_054","repair_landing_055","repair_flight_055"]
const LEFT := 6183.75
const RIGHT := 6363.0
const ROW := 28.0
const ENDS:=["repair_flight_028","repair_flight_002","repair_flight_055"]
const END_GRADIENT:="""
shader_type canvas_item;
render_mode unshaded;
uniform vec2 ends;
uniform bool reverse;
uniform bool eastern;
varying vec2 p;
void vertex(){p=VERTEX;}
void fragment(){
	float f=smoothstep(ends.x,ends.y,p.x);
	COLOR.a*=reverse?1.0-f:f;
	if(eastern){
		float surface=3742.69-(p.x-6705.0)*(p.x<6705.0?.812:.9114);
		float h=p.y-surface;
		float edge=134.0 + 15.0*sin(p.x*.087) + 11.0*sin(p.x*.167) + 4.0*cos(p.x*.368);
		float weather=1.0-smoothstep(edge-38.,edge+18.,h);
		COLOR.a*=mix(weather,1.,smoothstep(6746.,6787.5,p.x));
	}
}
"""
var upper := PackedVector2Array()
var lower := PackedVector2Array()
var legacy: Array[CanvasItem] = []
var arch: Node2D
var deck: Node2D
var faces: Node2D
var bank: Node2D
var deck_samples := PackedVector2Array()
var split_lip: ShaderMaterial

func _group(title: String, z: int) -> Node2D:
	var group := Node2D.new()
	group.name = title
	group.z_index = z
	add_child(group)
	return group

func configure(world: Node2D) -> void:
	name = "P04_Path"
	world.add_child(self)
	upper = _profile(world, UPPER)
	lower = _profile(world, LOWER)
	for child in world.get_children():
		if child is Polygon2D and str(child.name).begins_with("TerrainSkin_"):
			var id := str(child.name).trim_prefix("TerrainSkin_").rsplit("_",true,1)[0]
			if id in UPPER or id in LOWER:
				legacy.append(child)
				if id in ENDS:
					_overlap(child,id)
				elif id=="repair_flight_001" and child.has_node("NaturalRoad_repair_flight_001"):
					# Keep the clipped moss band where the shaft meets the path.
					# Only the broad rock backing is replaced by our custom bank.
					child.self_modulate=Color.TRANSPARENT
					var edge:=child.get_node("NaturalRoad_repair_flight_001") as Node2D
					edge.z_index=2
					var transition:=ShaderMaterial.new()
					var fade:=Shader.new()
					fade.code="""shader_type canvas_item;
varying float x;
void vertex(){x=VERTEX.x;}
void fragment(){
	COLOR.a*=smoothstep(5887.5,5933.0,x)*(1.0-smoothstep(5945.0,6040.0,x));
}"""
					transition.shader=fade
					for part in edge.get_children():
						if part is Polygon2D:part.material=transition
						elif part is Sprite2D:
							part.set_meta("bank_below_sign",true)
							part.hide()
				else:
					child.hide()
	faces = _group("RockFaces",-2)
	arch = _group("LowerPath",1)
	bank = _group("MoonlitShoulder",0)
	deck = _group("RopeBridge",1)
	# The second row descends into the valley. It has no horizontal ledge.
	_base(lower,lower[0].x,lower[-1].x,520.0)
	_base(upper,upper[0].x,upper[3].x+350.0,450.0)
	_lip(lower,lower[0].x,lower[-1].x,0)
	_lip(upper,upper[0].x,LEFT,1)
	_lip(upper,RIGHT,upper[-1].x,2)
	_bridge()
	# Clip the actual raised lip at the bottom of the opening as well as
	# the moss overlay. Its four nearest authored channel points form a trapezoid.
	var cut:PackedVector2Array=world.central_split.cut
	var i:=0
	for k in cut.size():
		if cut[k].y>cut[i].y:i=k
	var shader:=Shader.new()
	shader.code="""shader_type canvas_item;
uniform vec4 upper;
uniform vec4 lower;
uniform bool opened=false;
varying vec2 world_point;
void vertex(){world_point=VERTEX;}
void fragment(){
	if(opened && world_point.y<=lower.y && world_point.y>=upper.y){
		float u=(world_point.y-upper.y)/max(1.,lower.y-upper.y);
		vec2 side=mix(upper.xz,lower.xz,u);
		if(world_point.x>=min(side.x,side.y) && world_point.x<=max(side.x,side.y)) discard;
	}
}"""
	split_lip=ShaderMaterial.new()
	split_lip.shader=shader
	split_lip.set_shader_parameter("upper",Vector4(cut[i-1].x,cut[i-1].y,cut[i+2].x,cut[i+2].y))
	split_lip.set_shader_parameter("lower",Vector4(cut[i].x,cut[i].y,cut[i+1].x,cut[i+1].y))
	bank.get_node("MossCorner").material=split_lip
	update_split(world.central_split.opened)

func update_split(opened:bool)->void:
	if split_lip!=null:split_lip.set_shader_parameter("opened",opened)

func _overlap(skin: Polygon2D, id: String) -> void:
	var mat:=ShaderMaterial.new()
	var effect:=Shader.new()
	effect.code=END_GRADIENT
	mat.shader=effect
	mat.set_shader_parameter("reverse",id==ENDS[0])
	mat.set_shader_parameter("eastern",id==ENDS[1])
	mat.set_shader_parameter("ends",[Vector2(5207,5320),Vector2(6650,6762),Vector2(7450,7615)][ENDS.find(id)])
	skin.material=mat
	skin.vertex_colors=PackedColorArray()
	for child in skin.find_children("*","Polygon2D",true,false): child.material=mat
	for child in skin.find_children("*","Sprite2D",true,false): child.hide()

func _profile(world: Node2D, ids: Array) -> PackedVector2Array:
	var spine := PackedVector2Array()
	for id in ids:
		var segment: PackedVector2Array = world.bodies[id].get_meta(&"platform_points").duplicate()
		if segment[0].x>segment[-1].x: segment.reverse()
		for q in segment:
			if spine.is_empty() or not q.is_equal_approx(spine[-1]): spine.append(q)
	return spine

func height(line: PackedVector2Array, x: float) -> float:
	for i in range(1,line.size()):
		if x <= line[i].x:
			return lerpf(line[i-1].y,line[i].y,clampf(inverse_lerp(line[i-1].x,line[i].x,x),0.0,1.0))
	return line[-1].y

func _xs(line: PackedVector2Array, a: float, b: float) -> Array[float]:
	var xs: Array[float]=[a]
	for p in line:
		if p.x>a and p.x<b: xs.append(p.x)
	xs.append(b)
	var result: Array[float] = []
	for i in range(1,xs.size()):
		var n:=maxi(1,ceili((xs[i]-xs[i-1])/11.0))
		for j in n: result.append(lerpf(xs[i-1],xs[i],float(j)/n))
	result.append(b)
	return result

func _skin(host: Node2D, title: String, tex: Texture2D, v: PackedVector2Array, t: PackedVector2Array, c: PackedColorArray, rows: int) -> Polygon2D:
	var poly:=Polygon2D.new()
	poly.name=title
	poly.texture=tex
	poly.texture_repeat=CanvasItem.TEXTURE_REPEAT_MIRROR
	poly.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	poly.polygon=v
	poly.uv=t
	poly.vertex_colors=c
	var cells: Array[PackedInt32Array] = []
	for i in range(0,v.size()-rows,rows):
		for j in range(rows-1):
			var k := i+j
			cells.append(PackedInt32Array([k,k+rows,k+rows+1,k+1]))
	poly.polygons=cells
	host.add_child(poly)
	return poly

func _base(line: PackedVector2Array, a: float, b: float, depth: float) -> void:
	var v := PackedVector2Array()
	var t := PackedVector2Array()
	var c := PackedColorArray()
	for x in _xs(line,a,b):
		var y:=height(line,x)
		var span:=depth - 47.0*sin(x*0.065) + 32.0*cos(x*0.116)
		var fade:=smoothstep(a,a+96.0,x)*(1.0-smoothstep(b-124.0,b,x))
		for h: float in [16.0,110.0,span-64.0,span]:
			v.append(Vector2(x,y+h))
			t.append(Vector2(x*1.135+(y+h)*0.46,(y+h)*1.34))
			var tint:=Color("7d95ad").lerp(Color("344960"),h/span)
			c.append(Color(tint,fade*(1.0-smoothstep(span-90.0,span,h))))
	_skin(faces,"Strata"+str(faces.get_child_count()),ROCK,v,t,c,4)

func _lip(line: PackedVector2Array, a: float, b: float, kind: int) -> void:
	var v := PackedVector2Array()
	var t := PackedVector2Array()
	var c := PackedColorArray()
	var samples := _xs(line,a,b)
	var length:=0.0
	var last:=Vector2(a,height(line,a))
	for x in samples:
		var y:=height(line,x)
		var contact:=Vector2(x,y)
		length+=last.distance_to(contact)
		last=contact
		var u:=length*1.34+float([354.0,48.0,617.0][kind])
		var depth:=165.0+16.0*sin(x*0.048)+11.0*cos(x*0.083)
		if kind==1:
			depth=lerpf(depth,58.0+8.0*sin(x*0.095),smoothstep(6015.0,6178.0,x))
		if kind==2:
			depth=lerpf(54.0,144.0,smoothstep(RIGHT,RIGHT+145.0,x))+12.0*sin(x*0.058)
		var ys: Array[float]=[-10.0,0.0,9.2,depth*0.31,depth*0.69,depth]
		var vs: Array[float]=[1.0,ROW,46.0,94.0,205.0,309.0]
		var cols: Array[Color]=[Color("d7ebff"),Color(1.12,1.105,1.05),Color("f6f7ff"),Color("b5c9df"),Color("8caac8"),Color("698aaf")]
		for r in ys.size():
			var fade:=1.0
			if kind==0: fade*=smoothstep(5902.0,6000.0,x)
			if kind==1:
				fade*=1.0-smoothstep(b-65.0,b+3.0,x+maxf(ys[r]-12.0,0.0)*0.88-52.0)
			elif kind==2:
				fade*=smoothstep(a-9.0,a+32.0,x-maxf(ys[r]-9.0,0.0)*0.45+24.0)
			if kind==0: fade*=1.0-smoothstep(7500.0,7634.0,x)
			if kind==1: fade*=smoothstep(5206.0,5290.0,x)
			if kind==2: fade*=1.0-smoothstep(6690.0,6785.0,x)
			v.append(Vector2(x,y+ys[r]))
			t.append(Vector2(u,vs[r]))
			var tint:=cols[r] if kind!=0 else cols[r]*Color("a2c2d7")
			c.append(Color(tint,fade))
	var strip:=_skin(arch if kind==0 else bank,["Gorge","MossCorner","RiseCorner"][kind],LIP,v,t,c,6)
	strip.set_meta("registered_row",ROW)
	strip.set_meta("variant",kind)
	strip.set_meta("sample_count",samples.size())

func _bridge() -> void:
	# The plate has a level tread at row 246. Register it to the walkable
	# surface column by column, without letting a rope become a second ledge.
	var v:=PackedVector2Array()
	var uv:=PackedVector2Array()
	var colors:=PackedColorArray()
	for i in 15:
		var x:=lerpf(LEFT-3.0,RIGHT+3.0,i/14.0)
		var y:=height(upper,x)
		deck_samples.append(Vector2(x,y))
		for sy:float in [66.0,246.0,299.0,396.0]:
			v.append(Vector2(x,y+(sy-246.0)*.172))
			uv.append(Vector2(lerpf(49.0,1488.0,i/14.0),sy))
			colors.append(Color("cfdcf6") if sy<=246 else Color("acbbd5"))
	var mesh:=_skin(deck,"WeatheredPlanks",BRIDGE,v,uv,colors,4)
	mesh.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mesh.texture_repeat=CanvasItem.TEXTURE_REPEAT_DISABLED

