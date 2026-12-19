extends RefCounted

## Native polygon blockout. The empty rooms and connecting halls are subtracted
## from mountain/underworld masses. Vertical convex fragments preserve holes:
## CollisionPolygon2D never receives an inner ring that it would accidentally fill.
const MOUNTAIN_OUTLINE := [Vector2(160,620),Vector2(900,-1100),Vector2(1500,-1500),Vector2(2100,-1620),Vector2(2800,-1460),Vector2(3950,-1850),Vector2(5100,-2200),Vector2(6050,-2500),Vector2(7150,-2700),Vector2(7470,-2700),Vector2(7900,-2280),Vector2(8850,-1820),Vector2(10100,-1450),Vector2(11000,-1200),Vector2(11600,-1040),Vector2(11900,-80)]
const MAIN_NAMES := {
 "foot_base":["山门前庭","传送庭院"],
 "east_lower":["竹影坡","碎石坡","鹿鸣石室"],
 "east_middle":["东峰分岔厅","引弓长廊"],
 "east_upper":["望日坡","天光裂隙","后羿望日台"],
 "west_climb_main":["西行门廊","弓印石门","层岩厅","铁砧坡","铸火石梯","铁匠炉庭","炉后露台"],
 "central_climb_main":["炉顶返程口","古碑石室","中央长厅","斧印封廊","母亲封印室"],
 "summit_lower":["中峰上层梯厅","穿云斜廊"],
 "summit_middle":["悬松平台","山顶迎风坡"],
 "summit_upper":["峰顶石阶","劈山祭台"],
 "underworld_entry":["幽冥门庭","回声入口","忘川石窟","黑水空厅","残魂回廊","母亲魂室"],
}

static func _space(points:PackedVector2Array,height:float) -> PackedVector2Array:
 var polygon:=PackedVector2Array()
 var natural_floor:=_rough_floor(points)
 for p in natural_floor: polygon.append(p-Vector2(0,height))
 for i in range(natural_floor.size()-1,-1,-1): polygon.append(natural_floor[i])
 return polygon

static func _floor_noise(x:float) -> float:
 var left:float=floorf(x/70.0)*70.0
 var right:float=left+70.0
 var a:float=sin(left/113.0)*6.0+sin(left/47.0)*3.0
 var b:float=sin(right/113.0)*6.0+sin(right/47.0)*3.0
 return lerpf(a,b,(x-left)/70.0)

static func _rough_floor(points:PackedVector2Array) -> PackedVector2Array:
 var result:=PackedVector2Array()
 for i in range(points.size()-1):
  var a:=points[i];var b:=points[i+1]
  result.append(a+Vector2(0,_floor_noise(a.x)))
  var direction:float=signf(b.x-a.x)
  if is_zero_approx(direction):continue
  var x:float=(floorf(a.x/70.0)+1.0)*70.0 if direction>0 else (ceilf(a.x/70.0)-1.0)*70.0
  while (b.x-x)*direction>0.01:
   var point:=a.lerp(b,(x-a.x)/(b.x-a.x))
   point.y+=_floor_noise(x)
   result.append(point)
   x+=70.0*direction
 var end:=points[-1]
 result.append(end+Vector2(0,_floor_noise(end.x)))
 return result

static func _vault(points:PackedVector2Array,height:float,roof_profile:Array=[]) -> PackedVector2Array:
 var polygon:=PackedVector2Array()
 var weights:Array=[0.0,0.19,0.43,0.68,0.84,1.0]
 var roof:Array=roof_profile if not roof_profile.is_empty() else [0.78,0.96,1.10,0.91,1.05,0.80]
 for i in weights.size():
  var along:Vector2=points[0].lerp(points[-1],weights[i])
  polygon.append(along-Vector2(0,height*roof[i]))
 var natural_floor:=_rough_floor(points)
 for i in range(natural_floor.size()-1,-1,-1):polygon.append(natural_floor[i])
 return polygon

static func _region(kind:String) -> String:
 return "underworld" if kind=="underworld" else "mountain"

static func build(routes:Array) -> Dictionary:
 var rooms:Array=[]
 var corridors:Array=[]
 var graph:Dictionary={}
 var route_data:Dictionary={}
 var cuts:Array=[]
 var serial:=0
 var previous_by_region:Dictionary={}
 for route in routes:
  var points:PackedVector2Array=route.points
  var region:=_region(route.kind)
  var height:=240.0 if region=="mountain" else 290.0
  var corridor:Dictionary={"id":route.id,"name":route.id,"polygon":_space(points,height),"floor_points":points,"kind":"tunnel","region":region,"from":"","to":""}
  corridors.append(corridor)
  cuts.append(corridor)
  route_data[route.id]={"points":points,"jump_at":route.get("jump_at",[]),"reverse_jump_at":route.get("reverse_jump_at",[]),"region":region}
  var room_ids:Array=[]
  for i in range(points.size()-1):
   var floor:=PackedVector2Array([points[i],points[i+1]])
   var room_id: String="room_%s_%02d" % [route.id,i]
   var names:Array=MAIN_NAMES.get(route.id,[])
   var title:String=String(names[mini(i,names.size()-1)]) if not names.is_empty() else room_id
   var room_height:=height+float((serial*37)%180)
   if route.id=="central_climb_main" and i==3: room_height=300
   if route.id=="central_climb_main" and i==2: room_height=450
   if route.id=="west_climb_main" and i==1: room_height=280
   var kind:String="chamber"
   if route.id=="foot_base" and i==0:room_height=740
   if route.id=="east_lower" and i==0:room_height=660
   if route.id=="east_middle" and i==0:room_height=720
   if route.id=="west_climb_main" and i==4:room_height=720
   if route.id=="central_climb_main" and i==4:room_height=760
   if route.id=="underworld_entry" and i==0:room_height=760
   if route.id=="underworld_entry" and i==2:room_height=450
   if route.id=="underworld_entry" and i==4:room_height=720
   if route.id=="underworld_entry" and i==6:room_height=680
   if route.id=="summit_upper" or (route.id=="summit_middle" and i==1): kind="summit"
   if route.id=="east_upper" and i>=1: room_height=900; kind="terrace"
   # Local asymmetric vaults open one generous chamber instead of repeating
   # sharp roof teeth. The lower ring remains the exact rough collision floor.
   var roof_profile:Array=[]
   if route.id=="central_climb_main" and i==2:roof_profile=[0.78,0.98,1.18,1.30,1.07,0.80]
   if route.id=="underworld_entry" and i==0:roof_profile=[0.62,0.83,1.05,1.14,0.94,0.60]
   var room:Dictionary={"id":room_id,"name":title,"polygon":_vault(floor,room_height,roof_profile),"ceiling_height":room_height,"floor_points":_rough_floor(floor),"base_floor_points":floor,"kind":kind,"region":region,"decor_position":floor[0].lerp(floor[1],0.55)}
   rooms.append(room)
   cuts.append(room)
   graph[room_id]=[]
   room_ids.append(room_id)
   if room_ids.size()>1: _connect(graph,room_ids[-2],room_id)
   serial+=1
  corridor.from=room_ids[0]
  corridor.to=room_ids[-1]
  # Actual consecutive story halls share the same physical entry points.
  if previous_by_region.has(region):
   var previous:Dictionary=previous_by_region[region]
   if previous.points[-1].distance_to(points[0])<100:
    _connect(graph,previous.room_id,room_ids[0])
  previous_by_region[region]={"points":points,"room_id":room_ids[-1]}
 var portal_floor:=PackedVector2Array([Vector2(5900,2040),Vector2(6200,2040)])
 var portal_room:Dictionary={"id":"underworld_portal_vestibule","name":"幽冥传送门石庭","polygon":_vault(portal_floor,500),"floor_points":_rough_floor(portal_floor),"base_floor_points":portal_floor,"ceiling_height":500,"kind":"chamber","region":"underworld","decor_position":Vector2(6120,2040)}
 rooms.append(portal_room);cuts.append(portal_room);graph[portal_room.id]=[]
 _connect(graph,portal_room.id,"room_underworld_entry_00")
 # The western entry joins the foot at x5200. Furnace floor meets its upper return.
 _connect(graph,"room_foot_base_00","room_west_climb_main_00")
 _connect(graph,"room_west_climb_main_05","room_central_climb_main_00")
 var branches:Array=[
  {"id":"east_high_loop","name":"藤桥上层环廊","points":[Vector2(8930,-281.42),Vector2(9230,-505),Vector2(9450,-690),Vector2(9780,-930),Vector2(9990,-842),Vector2(10150,-775)],"from":"room_east_lower_02","to":"room_east_upper_00","region":"mountain","kind":"chamber"},
  {"id":"east_low_loop","name":"东峰根穴回环","points":[Vector2(7650,252),Vector2(7950,590),Vector2(8550,650),Vector2(9150,40),Vector2(9460,-280),Vector2(9900,-480),Vector2(9700,-589)],"from":"room_east_lower_01","to":"room_east_middle_01","region":"mountain","kind":"tunnel"},
  {"id":"west_upper_loop","name":"炉台双层回环","points":[Vector2(2700,-1000),Vector2(2360,-1170),Vector2(1930,-1300),Vector2(1700,-1160),Vector2(2100,-1000),Vector2(2450,-1000)],"from":"room_west_climb_main_03","to":"room_west_climb_main_06","region":"mountain","kind":"chamber"},
  {"id":"central_lower_loop","name":"古碑下层回环","points":[Vector2(3270,-1072.25),Vector2(3650,-705),Vector2(4100,-630),Vector2(4500,-1030),Vector2(4880,-1405)],"from":"room_central_climb_main_01","to":"room_central_climb_main_03","region":"mountain","kind":"tunnel"},
  {"id":"underworld_high_loop","name":"魂灯上层回环","points":[Vector2(5260,2140),Vector2(4990,1940),Vector2(4470,1770),Vector2(3930,1830),Vector2(3320,1990),Vector2(2970,2090)],"from":"room_underworld_entry_01","to":"room_underworld_entry_05","region":"underworld","kind":"chamber"},
  {"id":"underworld_low_loop","name":"黑水下层回环","points":[Vector2(4860,2194),Vector2(4540,2550),Vector2(3840,2680),Vector2(3130,2570),Vector2(2800,2260),Vector2(2600,2220),Vector2(2760,2050)],"from":"room_underworld_entry_02","to":"room_underworld_entry_05","region":"underworld","kind":"tunnel"},
  {"id":"reed_secret","name":"竹根藏室 · 小下穿台","points":[Vector2(8830,-424),Vector2(8420,-565),Vector2(7980,-560),Vector2(7640,-570)],"from":"branch_east_high_loop_01","to":"","region":"mountain","kind":"secret"},
  {"id":"west_ore_secret","name":"赤矿深窟","points":[Vector2(2100,-1000),Vector2(1800,-800),Vector2(1490,-670),Vector2(1050,-720)],"from":"branch_west_upper_loop_02","to":"","region":"mountain","kind":"secret"},
  {"id":"foot_root_secret","name":"山门根穴","points":[Vector2(6500,400),Vector2(6880,90),Vector2(7450,-150),Vector2(7900,-100)],"from":"room_foot_base_01","to":"","region":"mountain","kind":"secret"},
  {"id":"middle_memory_secret","name":"母亲记忆石龛","points":[Vector2(5540,-1560),Vector2(5840,-1910),Vector2(6320,-2100),Vector2(6590,-2270)],"from":"room_central_climb_main_04","to":"","region":"mountain","kind":"secret"},
  {"id":"echo_secret","name":"幽冥魂灯秘室 · 小下穿台","points":[Vector2(4070,1815),Vector2(3900,1940),Vector2(3550,2020),Vector2(3090,1870)],"from":"branch_underworld_high_loop_02","to":"","region":"underworld","kind":"secret"},
  {"id":"underworld_west_secret","name":"沉灯墓室","points":[Vector2(2800,2040),Vector2(2220,2240),Vector2(1680,2350),Vector2(1140,2190)],"from":"room_underworld_entry_05","to":"","region":"underworld","kind":"secret"},
 ]
 for branch in branches:
  var bp:=PackedVector2Array(branch.points)
  branch.from=_nearest_room(rooms,bp[0],branch.region)
  if branch.to!="":branch.to=_nearest_room(rooms,bp[-1],branch.region)
  for room in rooms:
   if room.id==branch.from:bp[0].y=_base_floor_at(room,bp[0].x,bp[0].y)
   if branch.to!="" and room.id==branch.to:bp[-1].y=_base_floor_at(room,bp[-1].x,bp[-1].y)
  var ids:Array=[]
  for i in range(bp.size()-1):
   var id:String="branch_%s_%02d" % [branch.id,i]
   var fp:=PackedVector2Array([bp[i],bp[i+1]])
   var branch_height:float=260.0 if branch.id=="underworld_low_loop" else 260.0+float(i%2)*90.0
   var room:Dictionary={"id":id,"name":branch.name+" · "+str(i+1),"floor_points":_rough_floor(fp),"base_floor_points":fp,"polygon":_vault(fp,branch_height),"kind":branch.kind,"region":branch.region,"decor_position":fp[0].lerp(fp[1],0.5)}
   rooms.append(room); cuts.append(room); graph[id]=[]; ids.append(id)
   if i>0: _connect(graph,ids[-2],id)
  _connect(graph,branch.from,ids[0])
  if branch.to!="": _connect(graph,ids[-1],branch.to)
  if branch.id=="east_high_loop":
   var junction:Dictionary={"id":"east_return_junction","name":"东峰上下层返程厅","floor_points":PackedVector2Array([bp[-2],bp[-1]]),"polygon":_vault(PackedVector2Array([bp[-2],bp[-1]]),600),"kind":"chamber","region":branch.region,"decor_position":bp[-1]}
   cuts.append(junction)
  var corridor:Dictionary={"id":branch.id,"name":branch.name,"polygon":_space(bp,235),"floor_points":bp,"kind":branch.kind,"region":branch.region,"from":branch.from,"to":branch.to}
  corridors.append(corridor);cuts.append(corridor)
  var cues:Array=[]
  if branch.id in ["east_high_loop","west_upper_loop","underworld_high_loop"]:cues.append(bp[0])
  if branch.id in ["underworld_low_loop","east_low_loop"]:cues.append(bp[-2])
  if branch.id in ["east_high_loop","underworld_high_loop"]:cues.append(bp[-2])
  route_data[branch.id]={"points":bp,"jump_at":cues,"region":branch.region}
 var masses:Array=[{"id":"huashan","outline":PackedVector2Array(MOUNTAIN_OUTLINE),"bottom":950.0,"region":"mountain"},{"id":"underworld_mass","outline":PackedVector2Array([Vector2(780,1100),Vector2(6500,1100)]),"bottom":3220.0,"region":"underworld"}]
 var terrain:Array=[]
 for mass in masses: terrain.append_array(_subtract_spaces(mass,cuts))
 var interior:Array=[
  {"id":"western_furnace_loop_floor","polygon":_solid_floor(PackedVector2Array([Vector2(2440,-1170),Vector2(2360,-1170),Vector2(1930,-1300)]),70.0),"kind":"mountain","chunk":13,"is_interior":true},
  {"id":"furnace_upper_gallery","polygon":_gallery_floor(PackedVector2Array([Vector2(2860,-1019.2),Vector2(3200,-1060),Vector2(3280,-1074),Vector2(3350,-1085.93)])),"kind":"mountain","chunk":16,"is_interior":true},
  {"id":"east_return_lip","polygon":_solid_floor(PackedVector2Array([Vector2(9160,-362.84),Vector2(9200,-377),Vector2(9500,-498),Vector2(9740,-607.2)]),67.0),"kind":"mountain","chunk":52,"is_interior":true},
  {"id":"soul_pedestal","polygon":PackedVector2Array([Vector2(2720,2040),Vector2(3050,2114),Vector2(3030,2200),Vector2(2750,2155)]),"kind":"underworld","chunk":15,"is_interior":true}
 ]
 for room in rooms:
  var bounds:=Rect2(room.polygon[0],Vector2.ZERO)
  for vertex in room.polygon:bounds=bounds.expand(vertex)
  if float(room.get("ceiling_height",0))<590 or bounds.size.x<500:continue
  var fp:PackedVector2Array=room.floor_points
  var ledge_at:=fp[0].lerp(fp[-1],0.18)-Vector2(0,200)
  var first:=PackedVector2Array([ledge_at+Vector2(-70,0),ledge_at+Vector2(35,-12),ledge_at+Vector2(75,40),ledge_at+Vector2(-48,75)])
  interior.append({"id":"interior_"+String(room.id),"polygon":first,"kind":room.region,"chunk":int(ledge_at.x/180.0),"is_interior":true})
  var upper_at:=ledge_at+Vector2(-155,-150)
  var second:=PackedVector2Array([upper_at+Vector2(-75,0),upper_at+Vector2(60,-15),upper_at+Vector2(85,45),upper_at+Vector2(-50,90)])
  interior.append({"id":"upper_"+String(room.id),"polygon":second,"kind":room.region,"chunk":int(upper_at.x/180.0),"is_interior":true})
 # Upper return routes cross spacious halls. Give them real rock floors instead
 # of assuming overlapping empty-space polygons leave a floor in the middle.
 for route_id in ["east_high_loop","underworld_high_loop"]:
  var route:Dictionary=route_data[route_id]
  var fp:PackedVector2Array=route.points
  for i in range(1,fp.size()-2):
   var top:=_rough_floor(PackedVector2Array([fp[i],fp[i+1]]))
   if i==1:
    var lead:=Vector2(9160,-505) if route_id=="east_high_loop" else Vector2(5070,1940)
    top=PackedVector2Array([lead])+top
   var poly:=PackedVector2Array(top)
   var depth:=25.0 if route_id=="east_high_loop" and i==1 else 100.0
   for j in range(top.size()-1,-1,-1):
    var local_depth:float=depth
    if route_id=="east_high_loop":
     var main_floor:=_main_east_floor(routes,top[j].x)
     local_depth=minf(depth,maxf(18.0,main_floor-top[j].y-95.0))
    if route_id=="underworld_high_loop":
     # The broad upper gallery has a rock belly, tapering into its entrances.
     # Keep 280 units beneath it above the lower story floor wherever it grows;
     # narrow existing entry clearances retain their original 100-unit depth.
     var lower_floor:=_main_underworld_floor(routes,top[j].x)
     var available_depth:=minf(180.0,maxf(depth,lower_floor-top[j].y-284.0))
     var belly_weight:=maxf(0.0,1.0-absf(top[j].x-4450.0)/400.0)
     local_depth=lerpf(depth,available_depth,belly_weight)
    poly.append(top[j]+Vector2(0,local_depth+sin(float(j)*1.4)*4.0))
   interior.append({"id":"rock_floor_%s_%02d" % [route_id,i],"polygon":poly,"kind":route.region,"chunk":int(top[0].x/180.0),"is_interior":true})
 terrain.append_array(interior)
 var total_length:=0.0
 for corridor in corridors:
  var fp:PackedVector2Array=corridor.floor_points
  for i in range(fp.size()-1): total_length+=fp[i].distance_to(fp[i+1])
 return {"rooms":rooms,"corridors":corridors,"room_graph":graph,"terrain_polygons":terrain,"interior_solids":interior,"traversal_routes":route_data,"surface_statistics":{"solid_floor_sections":rooms.size(),"drop_through_sections":2,"drop_through_length":180.0,"solid_traversal_length":total_length,"count_denominator":"named traversable floor sections plus explicitly marked semisolid ledges","count_ratio":2.0/float(rooms.size()+2),"length_ratio":180.0/(total_length+180.0)}}

static func _gallery_floor(points:PackedVector2Array) -> PackedVector2Array:
 var top:=_rough_floor(points)
 var polygon:=PackedVector2Array(top)
 for i in range(top.size()-1,-1,-1):
  var depth:=minf(95.0,45.0+(top[i].x-top[0].x)*0.35)
  polygon.append(top[i]+Vector2(0,depth))
 return polygon

static func _solid_floor(points:PackedVector2Array,depth:float) -> PackedVector2Array:
 var top:=_rough_floor(points)
 var polygon:=PackedVector2Array(top)
 for i in range(top.size()-1,-1,-1):polygon.append(top[i]+Vector2(0,depth))
 return polygon

static func _base_floor_at(room:Dictionary,x:float,fallback:float) -> float:
 var points:PackedVector2Array=room.get("base_floor_points",room.floor_points)
 for i in range(points.size()-1):
  if x>=minf(points[i].x,points[i+1].x)-0.01 and x<=maxf(points[i].x,points[i+1].x)+0.01 and absf(points[i].x-points[i+1].x)>0.01:
   return _line_y(PackedVector2Array([points[i],points[i+1]]),x)
 return fallback

static func _main_east_floor(routes:Array,x:float) -> float:
 for route in routes:
  if not String(route.id).begins_with("east_"):continue
  var points:PackedVector2Array=route.points
  for i in range(points.size()-1):
   if x>=points[i].x and x<=points[i+1].x:
    return _line_y(PackedVector2Array([points[i],points[i+1]]),x)
 return 1000.0

static func _main_underworld_floor(routes:Array,x:float) -> float:
 for route in routes:
  if route.id!="underworld_entry":continue
  var points:PackedVector2Array=route.points
  for i in range(points.size()-1):
   if x>=minf(points[i].x,points[i+1].x) and x<=maxf(points[i].x,points[i+1].x):
    return _line_y(PackedVector2Array([points[i],points[i+1]]),x)
 return -INF
static func _nearest_room(rooms:Array,point:Vector2,region:String) -> String:
 var nearest: String=""
 var distance:=INF
 for room in rooms:
  if room.region!=region:continue
  var fp:PackedVector2Array=room.floor_points
  for i in range(fp.size()-1):
   var near:=Geometry2D.get_closest_point_to_segment(point,fp[i],fp[i+1])
   var current:=near.distance_to(point)
   if current<distance:
    distance=current;nearest=room.id
 return nearest

static func _connect(graph:Dictionary,a:String,b:String) -> void:
 if not graph.has(a) or not graph.has(b): return
 if not b in graph[a]: graph[a].append(b)
 if not a in graph[b]: graph[b].append(a)

static func _line_y(segment:PackedVector2Array,x:float) -> float:
 return lerpf(segment[0].y,segment[1].y,(x-segment[0].x)/(segment[1].x-segment[0].x))

static func _crossings(poly:PackedVector2Array,x:float) -> Array:
 var crossings:Array=[]
 for i in poly.size():
  var a:=poly[i];var b:=poly[(i+1)%poly.size()]
  if absf(a.x-b.x)<0.001: continue
  if x>minf(a.x,b.x) and x<maxf(a.x,b.x):
   var edge:=PackedVector2Array([a,b])
   crossings.append({"y":_line_y(edge,x),"edge":edge})
 crossings.sort_custom(func(a,b):return a.y<b.y)
 return crossings

static func _subtract_spaces(mass:Dictionary,cuts:Array) -> Array:
 var outline:PackedVector2Array=mass.outline
 var boundaries:Array[float]=[]
 for p in outline: boundaries.append(p.x)
 var relevant:Array=[]
 for cut in cuts:
  if cut.region!=mass.region:continue
  relevant.append(cut.polygon)
  for p in cut.polygon:
   if p.x>=outline[0].x and p.x<=outline[-1].x:boundaries.append(p.x)
 var grid_x:float=outline[0].x
 while grid_x<outline[-1].x:
  boundaries.append(grid_x);grid_x+=180.0
 boundaries.sort()
 var xs:Array[float]=[]
 for x in boundaries:
  if xs.is_empty() or x-xs[-1]>0.01:xs.append(x)
 xs=_split_edge_crossings(xs,relevant,outline)
 var result:Array=[]
 for n in range(xs.size()-1):
  var left:=xs[n];var right:=xs[n+1];var mid:float=(left+right)*0.5
  var top_edge:=PackedVector2Array()
  for i in range(outline.size()-1):
   if mid>outline[i].x and mid<outline[i+1].x:top_edge=PackedVector2Array([outline[i],outline[i+1]]);break
  if top_edge.is_empty():continue
  var base_top:=_line_y(top_edge,mid)
  var intervals:Array=[]
  for poly in relevant:
   var hit:=_crossings(poly,mid)
   for i in range(0,hit.size()-1,2):
    if hit[i+1].y<=base_top or hit[i].y>=mass.bottom:continue
    intervals.append({"top":hit[i],"bottom":hit[i+1]})
  intervals.sort_custom(func(a,b):return a.top.y<b.top.y)
  var cursor:Dictionary={"y":base_top,"edge":top_edge}
  for interval in intervals:
   if interval.top.y>cursor.y+0.01:
    _append_fragment(result,mass,left,right,cursor.edge,interval.top.edge)
   if interval.bottom.y>cursor.y:cursor=interval.bottom
  if cursor.y<float(mass.bottom)-0.01:
   _append_fragment(result,mass,left,right,cursor.edge,PackedVector2Array([Vector2(left,mass.bottom),Vector2(right,mass.bottom)]))
 return result

static func _split_edge_crossings(xs:Array[float],polygons:Array,outline:PackedVector2Array) -> Array[float]:
 var all_edges:Array=[]
 var outlines:Array=polygons.duplicate()
 outlines.append(outline)
 for poly in outlines:
  for i in poly.size():
   var a:Vector2=poly[i];var b:Vector2=poly[(i+1)%poly.size()]
   if absf(a.x-b.x)>0.001:all_edges.append(PackedVector2Array([a,b]))
 var split_x:Array[float]=xs.duplicate()
 for n in range(xs.size()-1):
  var left:=xs[n];var right:=xs[n+1];var mid:float=(left+right)*0.5
  var active:Array=[]
  for edge in all_edges:
   if mid>minf(edge[0].x,edge[1].x) and mid<maxf(edge[0].x,edge[1].x):active.append(edge)
  for i in active.size():
   for j in range(i+1,active.size()):
    var d_left:=_line_y(active[i],left)-_line_y(active[j],left)
    var d_right:=_line_y(active[i],right)-_line_y(active[j],right)
    if d_left*d_right < -0.001:
     var cross_x:float=left+(right-left)*d_left/(d_left-d_right)
     if cross_x>left+0.01 and cross_x<right-0.01:split_x.append(cross_x)
 split_x.sort()
 var result:Array[float]=[]
 for x in split_x:
  if result.is_empty() or x-result[-1]>0.01:result.append(x)
 return result

static func _append_fragment(result:Array,mass:Dictionary,left:float,right:float,top:PackedVector2Array,bottom:PackedVector2Array) -> void:
 var tl:=_line_y(top,left);var tr:=_line_y(top,right)
 var bl:=_line_y(bottom,left);var br:=_line_y(bottom,right)
 # Intersecting room boundaries may change order inside a slab. Clamp degenerate
 # ends to a triangle rather than letting concave/inverted collision be created.
 if tl>bl:var center:float=(tl+bl)*0.5;tl=center;bl=center
 if tr>br:var center:float=(tr+br)*0.5;tr=center;br=center
 if (bl-tl)+(br-tr)<0.1:return
 var polygon:=PackedVector2Array()
 for vertex in [Vector2(left,tl),Vector2(right,tr),Vector2(right,br),Vector2(left,bl)]:
  if polygon.is_empty() or vertex.distance_squared_to(polygon[-1])>0.000001:polygon.append(vertex)
 if polygon.size()>1 and polygon[0].distance_squared_to(polygon[-1])<=0.000001:polygon.remove_at(polygon.size()-1)
 if polygon.size()<3:return
 # Local triangle cross products avoid cancellation at large world coordinates.
 # Subpixel fragments cannot provide a meaningful collision surface.
 var doubled_area:=0.0
 for i in range(1,polygon.size()-1):doubled_area+=(polygon[i]-polygon[0]).cross(polygon[i+1]-polygon[0])
 if absf(doubled_area)*0.5<1.0:return
 result.append({"id":"terrain_%s_%04d" % [mass.id,result.size()],"polygon":polygon,"kind":mass.region,"chunk":int(left/180.0)})
