extends SceneTree
const ExistingGeometry = preload('res://terrain_geometry.gd')
func vecs(values: Array) -> PackedVector2Array:
 var result := PackedVector2Array()
 for p in values:result.append(Vector2(p[0],p[1]))
 return result
func json_poly(poly:PackedVector2Array)->Array:
 var result:=[]
 for p in poly:result.append([snappedf(p.x,0.0001),snappedf(p.y,0.0001)])
 return result
func _initialize()->void:
 var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string('res://data/painted_collision.json'))
 var masks:Array=[]
 for corridor in data.get('repair_corridors',[]):
  masks.append({'id':'repair_clearance','region':corridor.region,'polygon':vecs(corridor.polygon)})
 for item in data.solids:
  if item.kind not in ['stair','bridge']:continue
  var floor:=vecs(item.surface)
  # Extend head clearance sideways at both entry/exit by the character half width.
  var delta:Vector2=(floor[1]-floor[0]).normalized()*2.5
  var last_delta:Vector2=(floor[-1]-floor[-2]).normalized()*2.5
  floor[0]-=delta;floor[-1]+=last_delta
  var mask:=PackedVector2Array()
  var headroom:float=16.0 if item.kind!='bridge' else 10.0
  for p in floor:mask.append(p-Vector2(0,headroom))
  for i in range(floor.size()-1,-1,-1):mask.append(floor[i]+Vector2(0,0.02))
  masks.append({'id':item.id,'region':item.region,'polygon':mask})
 var changed:=[]
 var count:=0
 for item in data.solids:
  if String(item.id).begins_with('repair_'):continue
  var poly:=vecs(item.polygon)
  var cuts:Array=[]
  for mask in masks:
   if mask.id==item.id:continue
   if mask.region!=item.region:continue
   # These drawn stairs fold in perspective behind the foreground court.
   # Their clearance can remove the distant rock belly, never this landing.
   if item.id=='central_main_landing' and mask.id=='central_main_first_steps':continue
   if not Geometry2D.intersect_polygons(poly,mask.polygon).is_empty():cuts.append(mask.polygon)
  if cuts.is_empty():continue
  var xs:Array[float]=[]
  for p in poly:xs.append(p.x)
  for cut in cuts:
   for p in cut:xs.append(p.x)
  xs.sort()
  var unique:Array[float]=[]
  for x in xs:
   if unique.is_empty() or x-unique[-1]>.0001:unique.append(x)
  xs=ExistingGeometry._split_edge_crossings(unique,cuts,poly)
  var fragments:Array=[]
  for slab in range(xs.size()-1):
   var left:float=xs[slab];var right:float=xs[slab+1];var mid:float=(left+right)*.5
   if right-left<.0001:continue
   var base:Array=ExistingGeometry._crossings(poly,mid)
   var intervals:Array=[]
   for cut in cuts:
    var crossing:Array=ExistingGeometry._crossings(cut,mid)
    for j in range(0,crossing.size()-1,2):intervals.append({'top':crossing[j],'bottom':crossing[j+1]})
   intervals.sort_custom(func(a,b):return a.top.y<b.top.y)
   for j in range(0,base.size()-1,2):
    var cursor:Dictionary=base[j]
    var bottom:Dictionary=base[j+1]
    for interval in intervals:
     if interval.bottom.y<=cursor.y or interval.top.y>=bottom.y:continue
     if interval.top.y>cursor.y+.001:ExistingGeometry._append_fragment(fragments,{'id':item.id,'region':item.region},left,right,cursor.edge,interval.top.edge)
     if interval.bottom.y>cursor.y:cursor=interval.bottom
     if cursor.y>=bottom.y:break
    if cursor.y<bottom.y-.001:ExistingGeometry._append_fragment(fragments,{'id':item.id,'region':item.region},left,right,cursor.edge,bottom.edge)
  var polygons:Array=[]
  for fragment in fragments:
   if not Geometry2D.triangulate_polygon(fragment.polygon).is_empty():polygons.append(json_poly(fragment.polygon))
  # Keep each originally traced top as a thin, fully solid skin. This is a
  # subset of the original rock, so no invisible floor is introduced. Clearance
  # masks only remove lower rock projections, including their visual overlap.
  # The same masks must also trim that skin: a preserved top that survives
  # inside another stair/bridge corridor is a 0.4px ceiling hanging as little
  # as 7.7px above the lower floor, which wedges the 58-unit character between
  # the floor and the skin instead of letting it walk through.
  var surface:=vecs(item.surface)
  for segment in range(surface.size()-1):
   var a:Vector2=surface[segment];var b:Vector2=surface[segment+1]
   var skin:=PackedVector2Array([a,b,b+Vector2(0,0.4),a+Vector2(0,0.4)])
   for original_piece in Geometry2D.intersect_polygons(skin,poly):
    if Geometry2D.triangulate_polygon(original_piece).is_empty():continue
    var pieces:Array[PackedVector2Array]=[original_piece]
    for cut in cuts:
     var kept:Array[PackedVector2Array]=[]
     for piece in pieces:
      if Geometry2D.intersect_polygons(piece,cut).is_empty():kept.append(piece)
      else:
       for remainder in Geometry2D.clip_polygons(piece,cut):kept.append(remainder)
     pieces=kept
    for piece in pieces:
     if not Geometry2D.triangulate_polygon(piece).is_empty():polygons.append(json_poly(piece))
  item.collision_polygons=polygons
  item.clearance_trimmed=true
  changed.append(item.id);count+=polygons.size()
 data.clearance_policy={'headroom_source_pixels':10.0,'stair_slope_and_half_width_allowance_source_pixels':6.0,'stair_mask_headroom_source_pixels':16.0,'repair_route_clearance_source_pixels':140.0,'protected_original_top_skin_source_pixels':0.4,'character_height_source_pixels':58.0/7.5,'horizontal_entry_exit_padding_source_pixels':2.5,'method':'Vertical slabs subtract stair and repair-route corridors from original solids and their preserved skins. Visible added stair flights and landings define the revised traversable routes; original image and hero assets are preserved. Repair stairs are intentionally semi-solid and support down+jump.','trimmed_solids':changed,'solid_fragments':count}
 var out:=FileAccess.open('res://data/painted_collision.json',FileAccess.WRITE)
 out.store_string(JSON.stringify(data,'  ',false));out.close()
 print('PAINTED_CLEARANCE trimmed=',changed.size(),' convex_fragments=',count)
 quit()
