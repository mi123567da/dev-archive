extends SceneTree
const DATA := preload("res://map_data.gd")
const CURRENT := preload("res://terrain_geometry.gd")
const BEFORE := preload("res://backups/2026-10-02-地形优化/terrain_geometry.before.gd")
func _initialize() -> void:
 var routes:Array=DATA.sampled_routes(DATA.MAIN_ROUTE_PLATFORMS)
 var before:Dictionary=BEFORE.build(routes)
 var after:Dictionary=CURRENT.build(routes)
 var floor_changes:=0
 var room_shapes:=[]
 for i in after.rooms.size():
  if after.rooms[i].floor_points!=before.rooms[i].floor_points:floor_changes+=1
  if after.rooms[i].polygon!=before.rooms[i].polygon:room_shapes.append(after.rooms[i].id)
 print("ROOM_SHAPES ",room_shapes," floor_changes=",floor_changes)
 print("ROUTES_IDENTICAL ",before.traversal_routes==after.traversal_routes)
 var grown_vertices:=0
 var minimum_clearance:=INF
 var maximum_added_depth:=0.0
 var changed_solids:=[]
 for i in after.interior_solids.size():
  var old:Dictionary=before.interior_solids[i]
  var new:Dictionary=after.interior_solids[i]
  if old.polygon==new.polygon:continue
  changed_solids.append(new.id)
  var half:int=new.polygon.size()/2
  for j in half:
   var bottom:Vector2=new.polygon[half+j]
   var previous:Vector2=old.polygon[half+j]
   var added:float=bottom.y-previous.y
   if added<0.001:continue
   grown_vertices+=1
   maximum_added_depth=maxf(maximum_added_depth,added)
   var lower:float=CURRENT._main_underworld_floor(routes,bottom.x)+CURRENT._floor_noise(bottom.x)
   minimum_clearance=minf(minimum_clearance,lower-bottom.y)
 print("SOLID_SHAPES ",changed_solids," grown_vertices=",grown_vertices," max_added_depth=",maximum_added_depth," minimum_actual_clearance=",minimum_clearance)
 for id in ["east_high_loop","east_low_loop","west_upper_loop","central_lower_loop","underworld_high_loop","underworld_low_loop"]:
  var path:PackedVector2Array=after.traversal_routes[id].points
  var length:=0.0
  for i in range(path.size()-1):length+=path[i].distance_to(path[i+1])
  print("LOOP_LENGTH ",id," length=",length," ideal_seconds=",length/390.0)
 quit(0 if floor_changes==0 and before.traversal_routes==after.traversal_routes and minimum_clearance>=275.0 else 1)