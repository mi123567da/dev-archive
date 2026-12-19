extends SceneTree
func _initialize() -> void:
 var file := FileAccess.open('res://data/painted_collision.json',FileAccess.READ)
 var data: Dictionary = JSON.parse_string(file.get_as_text())
 var ids := {}
 var failures := []
 var faces := 0
 for item in data.solids:
  var id: String = item.id
  if ids.has(id): failures.append('duplicate '+id)
  ids[id]=true
  var poly := PackedVector2Array()
  for p in item.polygon: poly.append(Vector2(p[0],p[1]))
  var triangles := Geometry2D.triangulate_polygon(poly)
  if triangles.is_empty(): failures.append('invalid polygon '+id)
  faces += triangles.size()/3
  for fragment in item.get('collision_polygons',[]):
   var piece := PackedVector2Array()
   for p in fragment:piece.append(Vector2(p[0],p[1]))
   if Geometry2D.triangulate_polygon(piece).is_empty():failures.append('invalid clearance fragment '+id)
  if item.surface.size()<2: failures.append('empty floor '+id)
  # The declared visible top must exist in its own physical collision mesh.
  for segment in range(item.surface.size()-1):
   var a:=Vector2(item.surface[segment][0],item.surface[segment][1])
   var b:=Vector2(item.surface[segment+1][0],item.surface[segment+1][1])
   var sample:=a.lerp(b,0.5)+Vector2(0,0.15)
   var supported:=false
   for fragment in item.get('collision_polygons',[item.polygon]):
    var piece:=PackedVector2Array()
    for p in fragment:piece.append(Vector2(p[0],p[1]))
    if Geometry2D.is_point_in_polygon(sample,piece):supported=true;break
   if not supported:failures.append('unsupported declared floor '+id+' segment='+str(segment)+' at='+str(sample))
  if item.kind!='rock' and item.wall_climbable: failures.append('non-rock climbable '+id)
  if item.one_way: failures.append('unexpected one way '+id)
 for key in data.landmarks:
  if not ids.has(data.landmarks[key].surface_id):failures.append('missing landmark floor '+key)
 for route in data.main_route+data.branch_paths:
  for w in route.waypoints:
   if not ids.has(w.surface_id):failures.append('missing waypoint floor '+str(w.surface_id))
 print('PAINTED_TRACE_VERIFY solids=',ids.size(),' triangles=',faces,' failures=',failures.size())
 for failure in failures:print('FAIL ',failure)
 quit(0 if failures.is_empty() else 1)
