extends RefCounted
## Only one-way aprons are replaced. The visible lip still belongs to the
## original platform, while solid cliffs keep their traced collision silhouette.
const RIMS:=preload("res://maps/terrain_v2/moon_ledge.gd")
const EDGE:=preload("res://maps/terrain_v2/field_art_0.png")
const PENDANT:=preload("res://maps/terrain_v2/field_art_1.png")
const STONES:=[preload("res://maps/terrain_v2/crag_0.png"),
	preload("res://maps/terrain_v2/crag_1.png"),preload("res://maps/terrain_v2/crag_2.png")]
const BANKS:=[
	[["repair_flight_002","repair_landing_002","repair_flight_003","repair_landing_003","repair_flight_004"],1,162.0],
	[["repair_flight_005"],2,134.0],
	[["repair_landing_004","repair_flight_016","repair_landing_016"],0,154.0],
	[["repair_landing_005","repair_flight_006","repair_landing_006"],2,131.0],
	[["repair_landing_007","repair_flight_007"],0,147.0],
	[["repair_flight_008","repair_landing_008"],1,119.0],
	[["repair_flight_009"],2,129.0],
	[["repair_landing_009","repair_flight_010","repair_landing_010"],1,143.0],
	[["repair_landing_011","repair_flight_011"],0,153.0],
	[["repair_landing_019","repair_flight_019","repair_landing_018"],1,164.0],
	[["repair_landing_020","repair_flight_020"],2,145.0],
	[["repair_landing_021","repair_flight_021"],1,149.0],
	[["repair_flight_022","repair_landing_022","repair_flight_023","repair_landing_023","repair_flight_024"],0,161.0],
	[["repair_landing_024","repair_flight_025","repair_landing_025"],0,164.0],
	[["repair_landing_026","repair_flight_026"],2,145.0],
	[["repair_flight_027","repair_landing_027"],1,176.0],
	[["repair_landing_029","repair_flight_030","repair_landing_030"],1,98.0],
	[["repair_landing_031","repair_flight_031"],2,132.0]]
const EXPOSED:={
	"central_mid_bridge_east":Rect2(6157,2743,485,58),
	"central_mid_court":Rect2(6692,2690,16,3),
	"central_stair_court":Rect2(7724,3213,289,115),
	"east_lower_span":Rect2(10634,3375,430,70),
	"east_mid_gate":Rect2(10521,3237,206,21),
	"central_summit_upper":Rect2(7559,775,256,34),
	"east_upper_landing":Rect2(11684,1914,319,30),
	"east_summit_steps":Rect2(11684,1618,152,134)}
# Separate exposed faces of central_waterfall_top. The two tiny crests
# below the stairs are solid too. Use only their own baked contact edges.
const FALL_FACES:={
	"Vault":Rect2(6030,1789,234,10),
	"Notch":Rect2(6261,2072,102,9),
	"Shelf":Rect2(6435,2079,273,54),
	"Spur":Rect2(6785,2145,11,5),
	"Tooth":Rect2(6877,2386,20,5)}
static func setup(map:Node2D,host:Node2D,edges:Dictionary)->Dictionary:
	var bodies:Dictionary=map.get("bodies")
	var covered:Dictionary={}
	for group in BANKS:
		var path:=PackedVector2Array()
		for id in group[0]:
			if not bodies.has(id) or not bodies[id].has_meta("platform_points"):
				path.clear()
				break
			var segment:PackedVector2Array=bodies[id].get_meta("platform_points").duplicate()
			if segment[0].x>segment[-1].x:segment.reverse()
			if not path.is_empty():
				if path[-1].distance_to(segment[0])>0.4:
					path.clear()
					break
				segment.remove_at(0)
			path.append_array(segment)
		if path.size()<2:continue
		var label:String=group[0][0]
		_strip(host,label,path,group[1],group[2])
		for id in group[0]:covered[id]=true
	# A rock lip follows the baked upper edge, including the curved end of
	# the summit. The old source image also contains removed rock here.
	for id:String in EXPOSED:
		var window:Rect2=EXPOSED[id]
		var samples:Dictionary={}
		for edge:Vector4 in edges:
			if edges[edge]!=id or edge.x>=edge.z or absf(edge.y-edge.w)>1.55*(edge.z-edge.x):continue
			if window.has_point(Vector2(edge.x,edge.y)) and window.has_point(Vector2(edge.z,edge.w)):
				samples[edge.x]=edge.y
				samples[edge.z]=edge.w
		if samples.size()<2:continue
		var keys:=samples.keys()
		keys.sort()
		var profile:=PackedVector2Array()
		for x in keys:profile.append(Vector2(x,samples[x]))
		var high:=id=="central_summit_upper"
		var stairs:=id=="east_summit_steps"
		if id in ["central_mid_bridge_east","east_lower_span"]:
			_short_bridge(host,profile,id=="east_lower_span")
		elif id=="central_mid_court":
			_foothold(host,id,profile,false)
		elif id=="central_stair_court":
			RIMS.trail(host,profile,"Solid_"+id,RIMS.GREEN,43.,Color("98abc2"))
			_strip(host,"CourtSpine",profile,2,162.)
			_cap(host,"StairNose",profile[0],1,.19)
			_hang(host,"StairApron",Vector2(7809,3298),Vector2(179,291),false)
			_hang(host,"StairReturn",Vector2(7936,3342),Vector2(122,117),true)
		elif id=="east_mid_gate":
			# The short right-hand shelf is solid, but is off the main trail.
			# Keep a stone lip on it with a colder, darker finish than the bend.
			RIMS.trail(host,profile,"Solid_"+id,RIMS.GREEN,51.0,Color("98abc2"))
			_strip(host,"Gate",profile,0,104.0)
			_cap(host,"GateLeft",profile[0],1,.238)
			host.get_child(-1).scale=Vector2(.60,1.) # Longer vines, same slot width.
			_cap(host,"GateRight",profile[-1],-1,.143)
			_hang(host,"GateLintel",Vector2(10653,3262),Vector2(146,54),true)
			_hang(host,"GateEave",Vector2(10693,3266),Vector2(86,78),false)
			_hang(host,"GateBeam",Vector2(10591,3289),Vector2(65,103),true)
			_hang(host,"GateAbutment",Vector2(10647,3393),Vector2(100,156),true)
		else:
			RIMS.trail(host,profile,"Solid_"+id,RIMS.SLATE if high else RIMS.GREEN,49.0 if high else (35.0 if stairs else 53.0),Color("e4e9f6"))
	_waterfall(host,edges)
	# These down-facing edges overhang the approach. The painted fringe
	# remains well above the next foothold. It has no bright horizontal lip.
	_strip(host,"Spur",PackedVector2Array([Vector2(11684,1755),Vector2(11737,1703),Vector2(11810,1658),Vector2(11854,1623),Vector2(11892,1589)]),2,66.0)
	if covered.is_empty():return covered
	# This old brown backing existed to hide an empty space below the
	# previous road. Keep the sunstone platforms readable against the sky.
	if covered.has("repair_flight_020"):
		var recess:=map.get_node_or_null(^"EastStepRecess") as CanvasItem
		if recess:recess.visible=false
	if covered.has("repair_landing_018"):
		_hang(host,"GatePier",Vector2(10554,3257),Vector2(69,114),true)
		_hang(host,"GateToe",Vector2(10547,3302),Vector2(54,98),false)
		_hang(host,"GateTurn",Vector2(10425,3253),Vector2(131,122),false)
		host.get_child(-1).z_index=0
		_cap(host,"TurnJoint",Vector2(10451,3240),-1,.135)
		# This lower contact is real. The 30-unit slot above it stays open.
		var notch:=PackedVector2Array([Vector2(10330.228,3388.602),Vector2(10458.382,3334.871),
			Vector2(10462.28,3333.3833),Vector2(10466.235,3332.1653),Vector2(10470.244,3331.218),
			Vector2(10474.309,3330.5413),Vector2(10478.428,3330.1353),Vector2(10482.6,3330),Vector2(10522.5,3330)])
		RIMS.trail(host,notch,"GateNotch",RIMS.GREEN,60.,Color("acbdd3"))
		_hang(host,"GateSupport",Vector2(10476,3351),Vector2(216,202),false)
	if covered.has("repair_landing_004"):
		_hang(host,"StairLanding",Vector2(7769,3135),Vector2(127,123),true)
	if covered.has("repair_landing_009"):
		_hang(host,"FallTurn",Vector2(6331,1997),Vector2(113,114),true)
	if covered.has("repair_landing_011"):
		_hang(host,"ReturnTurn",Vector2(6187,1550),Vector2(153,189),false)
	if covered.has("repair_landing_030"):
		_hang(host,"WestTurn",Vector2(4737,3341),Vector2(76,69),true)
	# The eastern wall has two separate exposed shelves. Their painted bases
	# belong under the solids, not on the traversable step between them.
	if map.bodies.has("east_summit") and map.bodies.has("east_upper_landing"):
		_hang(host,"Chute",Vector2(11719,1512),Vector2(138,125),true)
		_hang(host,"Vault",Vector2(12021,1648),Vector2(211,183),false)
		_hang(host,"Joint",Vector2(11994,1529),Vector2(73,164),true)
		_hang(host,"Arch",Vector2(11889,1619),Vector2(94,75),false)
		_cap(host,"SummitJoint",Vector2(11939,1523),1,.144)
		_cap(host,"EastLow",Vector2(12000,1942),-1,.213)
		_cap(host,"EastHigh",Vector2(12039,1444),1,.19)
		preload("res://maps/terrain_v2/altar_banks.gd").setup(host, edges)
	for key:String in ["repair_landing_005","repair_landing_006","repair_landing_007","repair_landing_008",
			"repair_landing_009","repair_landing_010","repair_landing_011","repair_landing_018","repair_landing_019",
			"repair_landing_021","repair_landing_025","repair_landing_026","repair_landing_027","repair_landing_029","repair_landing_030"]:
		if not covered.has(key):continue
		var profile:PackedVector2Array=bodies[key].get_meta("platform_points")
		var facing:=1 if key in ["repair_landing_005","repair_landing_007","repair_landing_009","repair_landing_011",
				"repair_landing_019","repair_landing_021","repair_landing_026","repair_landing_029"] else -1
		var foot:=profile[0] if (profile[0].x<profile[-1].x)==(facing==1) else profile[-1]
		_cap(host,key,foot,facing,.132 if facing==1 else .126)
	# Retain the lower masonry where the flights cross. Only skip the old
	# weathering brush there, otherwise isolated flecks project over the gap.
	if covered.has("repair_landing_029"):
		covered["repair_flight_029"]=false
		covered["repair_flight_032"]=false
	for node in map.get_children():
		if not node is Polygon2D or not str(node.name).begins_with("TerrainSkin_"):continue
		var id:=str(node.name).trim_prefix("TerrainSkin_").rsplit("_",true,1)[0]
		if covered.get(id,false):
			# Do not hide child contact art or change visibility on a body.
			node.self_modulate=Color.TRANSPARENT
	preload("res://maps/terrain_v2/west_banks.gd").setup(map,host,edges)
	preload("res://maps/terrain_v2/east_deck.gd").setup(map, host, edges)
	return covered

static func _cap(host:Node2D,id:String,anchor:Vector2,facing:int,ratio:float)->void:
	# Leftmost stone at (65,114), front lip at row 121. The walking line
	# stays within four world units of the real end of the platform.
	var scale:=Vector2(ratio*facing,ratio)
	var poly:=Polygon2D.new()
	poly.name="EndCap_"+id
	poly.z_index=1
	poly.position=anchor
	poly.texture=EDGE
	poly.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var points:=PackedVector2Array()
	var uv:=PackedVector2Array()
	var cols:=PackedColorArray()
	var parts:Array[PackedInt32Array]=[]
	for x:float in [0.,85.,285.,437.,565.]:
		for y:float in [70.,122.,340.,536.]:
			if points.size()>=4 and y!=70.:
				var k:=points.size()
				parts.append(PackedInt32Array([k-5,k-4,k,k-1]))
			var reach:=smoothstep(132.,308.,y)*ratio*44.
			var p:=(Vector2(x,y)-Vector2(87,121))*scale
			p.x-=reach*facing
			points.append(p)
			uv.append(Vector2(x,y))
			var alpha:=(1.-smoothstep(252.,559.,x))*(1.-smoothstep(319.,526.,y))
			cols.append(Color(Color("c7d8ed"),alpha))
	poly.polygon=points
	poly.uv=uv
	poly.vertex_colors=cols
	poly.polygons=parts
	host.add_child(poly)

static func _hang(host:Node2D,id:String,center:Vector2,size:Vector2,flip:bool)->void:
	var sheet:=Polygon2D.new()
	sheet.name="Overhang_"+id
	sheet.texture=PENDANT
	sheet.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Fade the top into the wall without adding another horizontal foothold.
	var points:=PackedVector2Array()
	var colors:=PackedColorArray()
	var parts:Array[PackedInt32Array]=[]
	var extent:=PENDANT.get_size()
	for y:float in [0.,36.,116.,extent.y]:
		var k:=points.size()
		if k>0:parts.append(PackedInt32Array([k-2,k-1,k+1,k]))
		for x:float in [0.,extent.x]:
			points.append(Vector2(x,y))
			colors.append(Color(1.,1.,1.,smoothstep(34.,116.,y)))
	sheet.polygon=points
	sheet.uv=points
	sheet.polygons=parts
	sheet.vertex_colors=colors
	sheet.offset=Vector2(-302,-32)
	sheet.scale=Vector2(-size.x if flip else size.x,size.y)/Vector2(490,498)
	sheet.position=center
	sheet.modulate=Color("9eafc9")
	sheet.z_index=-1
	host.add_child(sheet)

static func _strip(host:Node2D,label:String,line:PackedVector2Array,style:int,depth:float)->void:
	var vertices:=PackedVector2Array()
	var colors:=PackedColorArray()
	var uv:=PackedVector2Array()
	var tex:Texture2D=STONES[style]
	var length:=0.0
	for i in range(1,line.size()):length+=line[i-1].distance_to(line[i])
	var steps:=maxi(1,roundi(length/580.0))
	var last:=0.0
	for i in range(1,line.size()):
		var a:=line[i-1]
		var b:=line[i]
		var size:=a.distance_to(b)
		if size<0.01:continue
		var count:=ceili(size/12.0)
		for j in count:
			var ratio:=float(j)/count
			var ratio2:=float(j+1)/count
			var t:=(last+size*ratio)/length
			var t2:=(last+size*ratio2)/length
			var p:=a.lerp(b,ratio)
			var q:=a.lerp(b,ratio2)
			var u:=_sample(t,steps)
			var v:=_sample(t2,steps)
			var lowp:=p+Vector2(0,depth*_profile(t,p.x))
			var lowq:=q+Vector2(0,depth*_profile(t2,q.x))
			p.y+=4.0
			q.y+=4.0
			var bright:=Color("d8e7f6")
			var dark:=Color("839db9")
			vertices.append_array(PackedVector2Array([p,q,lowq,p,lowq,lowp]))
			uv.append_array(PackedVector2Array([Vector2(u,.268),Vector2(v,.268),Vector2(v,1),Vector2(u,.268),Vector2(v,1),Vector2(u,1)]))
			colors.append_array(PackedColorArray([bright,bright,dark,bright,dark,dark]))
		last+=size
	var data:=[]
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX]=vertices
	data[Mesh.ARRAY_COLOR]=colors
	data[Mesh.ARRAY_TEX_UV]=uv
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	var rock:=MeshInstance2D.new()
	rock.mesh=mesh
	rock.texture=tex
	rock.name="MoonCrag_"+label
	rock.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rock.texture_repeat=CanvasItem.TEXTURE_REPEAT_DISABLED
	rock.set_meta("trace",line)
	rock.z_index=-1
	host.add_child(rock)

static func _sample(t:float,n:int)->float:
	return .053+.894*pingpong(t*float(n),1.0)

static func _profile(t:float,x:float)->float:
	var taper:=smoothstep(0.0,0.064,minf(t,1.0-t))
	return (0.33+0.67*taper)*(1.0+.116*sin(x*.031)+.053*sin(x*.091))

static func _waterfall(host:Node2D,edges:Dictionary)->void:
	var faces:Dictionary={}
	for edge:Vector4 in edges:
		if edges[edge]!="central_waterfall_top" or edge.z<=edge.x or absf(edge.w-edge.y)>1.3*(edge.z-edge.x):continue
		for key:String in FALL_FACES:
			var window:Rect2=FALL_FACES[key]
			if not window.has_point(Vector2(edge.x,edge.y)) or not window.has_point(Vector2(edge.z,edge.w)):continue
			if not faces.has(key):faces[key]={}
			faces[key][edge.x]=edge.y
			faces[key][edge.z]=edge.w
			break
	for key:String in faces:
		var xs:Array=faces[key].keys()
		xs.sort()
		var line:=PackedVector2Array()
		for x in xs:line.append(Vector2(x,faces[key][x]))
		var label:="Fall"+key
		if key in ["Spur","Tooth"]:
			_hang(host,label,line[0]+Vector2(12,-78),Vector2(107,102),key=="Spur")
			_foothold(host,label,line,key=="Spur")
			continue
		var notch:=key=="Notch"
		RIMS.trail(host,line,label,RIMS.GREEN,32. if notch else 45.,Color("9fb5c9"))
		_strip(host,label,line,0,77. if notch else 127.)
		_cap(host,label+"Right",line[-1],-1,.108 if notch else .15)
		if key=="Vault":
			_hang(host,"FallWall",Vector2(6237,1830),Vector2(76,178),false)
		elif key=="Shelf":
			_cap(host,"FallsLeft",line[0],1,.16)
			_hang(host,"FallsRoot",Vector2(6578,2188),Vector2(223,241),true)

static func _foothold(host:Node2D,id:String,top:PackedVector2Array,flip:bool)->void:
	# Only the baked 9–17 px crest gets a light rim. The pendant narrows below it.
	var center:=top[0].lerp(top[-1],.5)
	_hang(host,id+"Foot",center+Vector2.DOWN*2.,Vector2(26,36),flip)
	var slab:=Sprite2D.new()
	slab.name="Foothold_"+id
	slab.texture=RIMS.ISLES[0]
	slab.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	slab.centered=false
	slab.offset=Vector2(-384,-RIMS.PLANE[0])
	slab.position=center
	slab.rotation=(top[-1]-top[0]).angle()
	slab.scale=Vector2((top[0].distance_to(top[-1])+4.)/702.,.062)
	slab.modulate=Color("c0d0e6")
	slab.z_index=1
	host.add_child(slab)

static func _short_bridge(host:Node2D,profile:PackedVector2Array,east:bool)->void:
	# The cut rope bridge ends before the authored path. Follow the actual
	# baked edge to the last plank, with the painted tread on row 246.
	# Lower the east handrail beneath the overhang, keeping the same tread.
	var rail:=.22 if east else .32
	var deck:=Polygon2D.new()
	deck.name="LowerSpan" if east else "MidBridge"
	deck.texture=preload("res://maps/trail_sample/trailcraft_0.png")
	deck.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var vertices:=PackedVector2Array()
	var uv:=PackedVector2Array()
	var parts:Array[PackedInt32Array]=[]
	for point in profile:
		var u:=remap(point.x,profile[0].x,profile[-1].x,63.,1476.)
		for row:float in [68.,246.,389.]:
			var k:=vertices.size()
			if k>=3 and row!=68.:parts.append(PackedInt32Array([k-4,k-3,k,k-1]))
			vertices.append(point+Vector2.DOWN*(row-246.)*(rail if row<=246. else .46))
			uv.append(Vector2(u,row))
	deck.polygon=vertices
	deck.uv=uv
	deck.polygons=parts
	deck.modulate=Color("bacbe7")
	host.add_child(deck)
