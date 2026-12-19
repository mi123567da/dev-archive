extends Node2D
## Painted props and static ink accents. All world anchors come from the same
## registered upper / lower contacts as the bridge. No collision children.
const SHRINE = preload("res://assets/map/mossy-cavern/huashan-oct02/shrine.png")
const STONE = preload("res://assets/map/foothill-courtyard/stone-lamp.png")
const BAMBOO = preload("res://assets/map/foothill-courtyard/botanical/bamboo.png")
const FERN = preload("res://assets/map/foothill-courtyard/botanical/fern.png")
const LITTER = preload("res://assets/map/foothill-courtyard/botanical/litter.png")
const INCENSE = preload("res://assets/map/foothill-courtyard/incense-table.png")
const INK := Color("101b29")
const GOLD := Color("efb75f")
const LIGHT := Color("fff5bd")
const CELLS:={"Pine":[5230,3610,620,340,3],"StepsAndShadows":[5360,3760,1320,334,2],"Signpost":[5990,3830,90,87,4],"Lotus":[6310,3850,150,150,4]}
const SIGNED_BAKES:="res://maps/trail_sample/plates/"
var path
var forest: Node2D
var resting: Node2D
var marks: Node2D
var lantern: Node2D
var wood: Node2D
var anchors: Dictionary={}
var rng:=RandomNumberGenerator.new()
var old_nodes: Array[CanvasItem]=[]
var soft: Array[Node2D]=[]
var world: Node2D

func layer(id: String, z: int, paint: Callable) -> Node2D:
	var page:=Node2D.new()
	page.name=id
	page.z_index=z
	var png:=SIGNED_BAKES+id+".png"
	if CELLS.has(id) and not ("bake" in OS.get_cmdline_user_args()) and FileAccess.file_exists(png):
		var bitmap:=Image.new()
		if bitmap.load_png_from_buffer(FileAccess.get_file_as_bytes(png))==OK:
			bitmap.generate_mipmaps()
			var tile:=Sprite2D.new()
			var spec:Array=CELLS[id]
			tile.texture=ImageTexture.create_from_image(bitmap)
			tile.centered=false
			tile.position=Vector2(spec[0],spec[1])
			tile.scale=Vector2.ONE/float(spec[4])
			tile.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			# SubViewport supplies premultiplied transparent pixels.
			var material:=ShaderMaterial.new()
			var shade:=Shader.new()
			shade.code="shader_type canvas_item; render_mode blend_premul_alpha,unshaded; varying vec4 tint; void vertex(){tint=COLOR;} void fragment(){COLOR=texture(TEXTURE,UV)*vec4(tint.rgb,1.0)*tint.a;}"
			material.shader=shade
			tile.material=material
			page.add_child(tile)
			page.set_meta("rendered_once",true)
	if paint.is_valid() and not page.has_meta("rendered_once"): page.draw.connect(paint)
	add_child(page)
	return page

func base(x: float, low:=false) -> Vector2:
	return Vector2(x,path.height(path.lower if low else path.upper,x))

func configure(map: Node2D, terrain: Node2D) -> void:
	name="P05_Markers"
	path=terrain
	world=map
	map.add_child(self)
	# Keep session HUD interaction and input intact. Suppress only
	# the duplicate floating label and sword line on the landscape.
	for child in map.get_children():
		if child.name==&"SwordEncounterMarker" or (child is Label and child.text.begins_with("剑术切磋")):
			child.self_modulate.a=0.0
	for prop in map.scene_props.get_children():
		if str(prop.name).begins_with("foothill_") or prop.name in [&"trial_entry_shrine",&"FoothillSilverMist"]:
			old_nodes.append(prop)
	for key in ["CourtyardPlants","Landmark_spawn"]:
		for child in map.get_node(key).get_children():
			if child is CanvasItem: old_nodes.append(child)
	for node in old_nodes: node.hide()
	forest=layer("Pine",-5,_pine)
	resting=layer("StoneAndBamboo",1,Callable())
	marks=layer("StepsAndShadows",2,_trace)
	wood=layer("Signpost",2,_sign)
	lantern=layer("Lotus",3,_lotus)
	_place("BambooWest",BAMBOO,5462,137,false,Color("90b4c7"))
	_place("Shrine",SHRINE,5585,116)
	_place("Censer",INCENSE,5668,41)
	_place("CourtyardLight",STONE,5735,74)
	_place("FernWest",FERN,5512,39,false,Color("8baab4"))
	_place("FallenGold",LITTER,5787,10,false,Color("c9af88"))
	_place("FernEast",FERN,6137,30,false,Color("9abcad"))
	_place("BambooEast",BAMBOO,6553,104,false,Color("93b6ce"))
	_place("StairLight",STONE,6503,61)
	_place("LowerFern",FERN,6088,23,true,Color("88a598"))
	_place("LowerLight",STONE,6602,51,true,Color("c6dafa"))
	_place("LowerLeaves",LITTER,6316,8,true,Color("daa961"))
	anchors["CarvedSign"]=base(6035)
	anchors["HangingLotus"]=base(6422)+Vector2(-37,60)
	soft.append(wood)
	soft.append(lantern)

func _place(id: String, tex: Texture2D, x: float, h: float, low:=false, tint:=Color.WHITE) -> void:
	var sprite:=Sprite2D.new()
	sprite.name=id
	sprite.texture=tex
	sprite.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.scale=Vector2.ONE*h/tex.get_height()
	sprite.modulate=tint
	anchors[id]=base(x,low)
	sprite.position=anchors[id]-Vector2(0,h*0.5-minf(4,h*0.06))
	sprite.set_meta("anchor",anchors[id])
	sprite.set_meta("low",low)
	resting.add_child(sprite)
	if h>23.0: soft.append(sprite)

func _process(_dt: float) -> void:
	if not world.player or not visible or world.session_paused: return
	# Lower contrast behind the moving silhouette, including mid-drop.
	var body: Vector2=world.player.global_position-Vector2(0,34)
	for item in soft:
		var p: Vector2=item.position
		if item==wood: p=anchors.CarvedSign-Vector2(0,32)
		if item==lantern: p=anchors.HangingLotus
		var gap: Vector2=(p-body)*Vector2(1,0.65)
		item.modulate.a=lerpf(0.035 if item==wood else 0.22,1.0,smoothstep(18,65,gap.length()))

func _pool(page: Node2D, center: Vector2, width: float, thickness: float, tint: Color, angle:=0.0) -> void:
	page.draw_set_transform(center,angle,Vector2(1,thickness/width))
	page.draw_circle(Vector2.ZERO,width,tint,true,-1,true)
	page.draw_set_transform(Vector2.ZERO)

func _halo(page: Node2D, p: Vector2, size: float) -> void:
	for i in range(26,0,-1):
		var f:=i/26.0
		page.draw_circle(p,size*f,Color(1.0,0.55,0.125,(1.0-f)*0.073),true,-1,true)
	page.draw_circle(p,3.0,LIGHT,true,-1,true)

func _trace() -> void:
	rng.seed=4026
	for s in resting.get_children():
		var p: Vector2=anchors[str(s.name)]
		var low:=bool(s.get_meta("low"))
		var slope:=base(p.x-1,low).direction_to(base(p.x+1,low)).angle()
		var span: float=s.texture.get_width()*s.scale.x*0.39
		_pool(marks,p+Vector2(0,3.7),span,2.65,Color("0713239a"),slope)
		_pool(marks,p+Vector2(0,2.4),span*.68,1.1,Color("0f1a26bb"),slope)
		if str(s.name).ends_with("Light"):
			_halo(marks,p-Vector2(0,s.texture.get_height()*s.scale.y*.49),37.5)
	_halo(marks,anchors.Shrine-Vector2(0,33.5),24)
	# Pairs of short worn sole marks run on the tread, below the player's toe.
	for low in [false,true]:
		for i in 16:
			var x:=5932.0+i*21.0 if not low else 6185.0+i*19.0
			if (not low and (x>6176.0 or absf(x-6035)<24.0)): continue
			var slope:=base(x-1,low).direction_to(base(x+1,low)).angle()
			var p:=base(x,low)+Vector2(0,2.0 if i%2==0 else 5.1)
			_pool(marks,p,5,1.5,Color("2f271e9b"),slope)
			_pool(marks,p-Vector2(0,0.65),3,0.67,Color("f8db94b0"),slope)
			_pool(marks,p+Vector2(5.1,1.2),1.65,0.85,Color("4d412fa6"),slope)
	for i in 82:
		var low:=i%3==1
		var x:=rng.randf_range(5410,6540) if not low else rng.randf_range(5994,6820)
		if not low and x>6180 and x<6370: continue
		var p:=base(x,low)+Vector2(0,rng.randf_range(4.0,12.0))
		var r:=rng.randf_range(.8,2.8)
		_pool(marks,p,r,r*0.53,Color("23313eaa"),-0.47)
		_pool(marks,p-Vector2(0,.76),r*.82,r*.34,Color("dad7b1a0"),-0.42)

func _sign() -> void:
	var foot: Vector2=anchors.CarvedSign
	_pool(wood,foot+Vector2(1,3),19,2.3,Color("061726a0"),-0.1)
	wood.draw_set_transform(foot,-.053)
	wood.draw_line(Vector2(0,2),Vector2(0,-56),INK,8,true)
	wood.draw_line(Vector2(0,1),Vector2(0,-56),Color("815337"),5.1,true)
	wood.draw_line(Vector2(-2,0),Vector2(-2,-56),GOLD,1,true)
	for j in 2:
		var p:=Vector2(3,-43+j*16)
		wood.draw_set_transform(foot+p,-.14 if j==0 else .16)
		var board:=PackedVector2Array([Vector2(-23,-6),Vector2(-5,-6.4),Vector2(13,-7),Vector2(22,0),Vector2(14,7),Vector2(-22,6),Vector2(-21,1),Vector2(-23,-6)])
		wood.draw_colored_polygon(board,Color("70442c") if j==0 else Color("25444a"))
		wood.draw_polyline(board,INK,2.25,true)
		wood.draw_polyline(board.slice(0,4),GOLD,1.25,true)
		wood.draw_line(Vector2(-19,4),Vector2(12,5),Color("ba8951"),.8,true)
		wood.draw_circle(Vector2(-16,-.4),1.1,LIGHT)
		if j==0:
			wood.draw_polyline([Vector2(-8,2),Vector2(-4,-2),Vector2(-1,1),Vector2(3,-3.2),Vector2(9,2)],LIGHT,1.5,true)
		else:
			wood.draw_polyline([Vector2(-8,-2),Vector2(-5,1),Vector2(0,3),Vector2(5,1),Vector2(8,-2)],GOLD,1.5,true)
			wood.draw_circle(Vector2(0,-1.9),2,LIGHT)
	wood.draw_set_transform(foot)
	for i in 3:
		wood.draw_line(Vector2(-4,-11+i*2),Vector2(5,-13+i*2),GOLD,1.1,true)
	wood.draw_polyline([Vector2(3,-13),Vector2(11,-10),Vector2(14,-13),Vector2(19,-10)],Color("b33c2b"),2.5,true)
	wood.draw_set_transform(Vector2.ZERO)

func _lotus() -> void:
	var p: Vector2=anchors.HangingLotus
	var hook:=PackedVector2Array([p+Vector2(0,-12),p+Vector2(0,-29),p+Vector2(5,-33),p+Vector2(28,-30),p+Vector2(36,-42)])
	lantern.draw_polyline(hook,INK,5,true)
	lantern.draw_polyline(hook,Color("e3a44e"),1.75,true)
	lantern.draw_arc(p+Vector2(9,-26),6,-PI,PI*.85,18,GOLD,1.5,true)
	lantern.draw_line(p,p+Vector2(0,29),INK,3,true)
	lantern.draw_line(p,p+Vector2(0,30),GOLD,1.1,true)
	lantern.draw_circle(p+Vector2(0,19),2.4,GOLD,true,-1,true)
	lantern.draw_line(p+Vector2(0,23),p+Vector2(0,32),Color("d57332"),2.8,true)
	_halo(lantern,p,59)
	for i in [-2,2,-1,1,0]:
		lantern.draw_set_transform(p+Vector2(i*3.7,5),i*.53)
		var leaf:=PackedVector2Array([Vector2(0,2),Vector2(-5,-2),Vector2(-5.5,-7),Vector2(0,-15),Vector2(5,-7),Vector2(5,-3),Vector2(0,2)])
		lantern.draw_colored_polygon(leaf,LIGHT if i==0 else Color("ffdc6a"))
		lantern.draw_polyline(leaf,Color("b85f22"),1.5,true)
		lantern.draw_polyline([Vector2(-3,-4),Vector2(0,-11),Vector2(2,-6)],Color("ffffe1"),2.6,true)
	lantern.draw_set_transform(Vector2.ZERO)
	_pool(lantern,p+Vector2(0,8.5),12,3,Color("7b3717"))
	_pool(lantern,p+Vector2(0,7.5),11,1.65,GOLD)

func _pine() -> void:
	rng.seed=471
	# Wind-flattened needle clusters over a tapering, forked bough.
	var root:=base(5429)+Vector2(0,21)
	var limbs: Array=[
		[[0,0],[21,-37],[25,-105],[49,-140],[96,-160],[141,-164],[172,-185],[239,-179],[272,-192],[291,-187]],
		[[26,-97],[9,-145],[-25,-171],[-92,-165],[-111,-180]],
		[[112,-161],[137,-192],[130,-208],[177,-227],[200,-223]],
		[[46,-137],[90,-127],[121,-109],[163,-120]],
		[[222,-179],[227,-195],[254,-213],[295,-205],[320,-221]],
		[[144,-165],[172,-150],[201,-147],[225,-153]]]
	for k in limbs.size():
		var pts: Array=limbs[k]
		for j in range(1,pts.size()):
			var a:=root+Vector2(pts[j-1][0],pts[j-1][1])
			var b:=root+Vector2(pts[j][0],pts[j][1])
			var w:=lerpf(29.0 if k==0 else 11.0,1.8,float(j-1)/(pts.size()-1))
			var normal:=(a-b).normalized().orthogonal()
			var steps:=maxi(4,ceili(a.distance_to(b)/3.5))
			var before:=a
			var width:=w
			for t in range(1,steps+1):
				var f:=float(t)/steps
				var knot:=a.lerp(b,f)+normal*(sin(f*PI)*sin(k*2.4+j*3.7)*6.0+rng.randf_range(-.6,.6))
				var radius:=w*(1.0-.2*f)+rng.randf_range(-.8,1.0)
				forest.draw_circle(knot,radius*.53,INK,true,-1,true)
				forest.draw_line(before,knot,INK,radius+1.8,true)
				for i in 9:
					var offset:=(i-4)*.104
					var from:=before+normal*width*offset
					var to:=knot+normal*radius*offset
					var tint:=Color("152536").lerp(Color("735b48"),rng.randf_range(0.0,.44))
					forest.draw_line(from,to,tint,maxf(.6,radius*.121),true)
				if t%3!=0:
					forest.draw_line(before+normal*width*.4,knot+normal*radius*.44,Color("a3b8aa8a"),.92,true)
				before=knot
				width=radius
	for limb in limbs:
		for slot in [-1,-2]:
			var hub:=root+Vector2(limb[slot][0],limb[slot][1])
			for j in 15:
				var p:=hub+Vector2(rng.randf_range(-38,39),rng.randf_range(-21,5))
				forest.draw_line(hub,p,Color("1b2a38"),1.65,true)
				var col:=Color("0c2130").lerp(Color("224353"),rng.randf())
				_pool(forest,p,8.7,3.5,col,-.1)
				for i in 29:
					var angle:=rng.randf_range(-3.3,.25)
					var end:=p+Vector2(cos(angle),sin(angle)*.75)*rng.randf_range(4.8,15.0)
					forest.draw_line(p,end,col,1.3,true)
					if i%3==0:
						forest.draw_line(end,end+Vector2(-3,-1.8),Color("69989090"),.92,true)
