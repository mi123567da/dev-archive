from pathlib import Path
p=Path(r'tools/painted_trace_verify.gd');s=p.read_text(encoding='utf-8-sig');s=s.replace("faces += triangles.size()/3", "faces += triangles.size()/3\n  for fragment in item.get('collision_polygons',[]):\n   var piece := PackedVector2Array()\n   for p in fragment:piece.append(Vector2(p[0],p[1]))\n   if Geometry2D.triangulate_polygon(piece).is_empty():failures.append('invalid clearance fragment '+id)")
p.write_text(s,encoding='utf-8')
