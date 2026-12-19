extends RefCounted
# Offscreen recording of the draw calls of the same GDScript used for the playable candidate.
var out := []
static var catalog := {}
static var shapes := []
var scale := 100.0

func n(a: float) -> float:
	return round(a*scale)/scale

func pts(v):
	var p := []
	for a in v:
		p.append(n(a.x))
		p.append(n(a.y))
	return p

func area(r: Rect2):
	return [n(r.position.x),n(r.position.y),n(r.size.x),n(r.size.y)]

func ink(c: Color):
	return "#"+c.to_html(c.a<0.997)

func draw_set_transform(p:Vector2,r:=0.0,s:=Vector2.ONE):
	out.append(["T",n(p.x),n(p.y),snappedf(r,0.001),n(s.x),n(s.y)])

func draw_circle(p,r,c,fill:=true,w:=-1.0,_aa:=false):
	out.append(["C",n(p.x),n(p.y),n(r),ink(c),0 if fill else w])

func draw_rect(r,c,fill:=true,w:=-1.0,_aa:=false):
	out.append(["R",area(r),ink(c),0 if fill else w])

func draw_arc(p,r,a,b,_count,c,w:=-1.0,_aa:=false):
	out.append(["A",n(p.x),n(p.y),n(r),snappedf(a,0.001),snappedf(b,0.001),ink(c),n(w)])

func draw_colored_polygon(p,c,_uv=null,_tex=null):
	out.append(["P",pts(p),ink(c)])

func draw_polygon(p,colors):
	var q: int = p.size()/2
	var extra = colors[1] if colors[1]!=colors[0] else colors[q]
	out.append(["P",pts(p),ink(colors[0]),ink(extra),1 if colors[1]!=colors[0] else q])

func draw_primitive(p,colors,_uv):
	if colors[0]==colors[-1]:
		draw_colored_polygon(p,colors[0])
	else:
		draw_polygon(p,colors)

func draw_line(a,b,c,w:=-1.0,_aa:=false):
	out.append(["L",pts([a,b]),ink(c),n(w)])

func draw_polyline(p,c,w:=-1.0,_aa:=false):
	out.append(["L",pts(p),ink(c),n(w)])

func draw_multiline(p,c,w:=-1.0,_aa:=false):
	for i in range(0,p.size(),2): draw_line(p[i],p[i+1],c,w)

func draw_texture_rect(t,r,_tile,c:=Color.WHITE):
	out.append(["I",t.resource_path.trim_prefix("res://"),area(r),ink(c)])

func draw_texture_rect_region(t,r,uv,c:=Color.WHITE):
	out.append(["I",t.resource_path.trim_prefix("res://"),area(r),ink(c),area(uv)])

func draw_mesh(m,t,pose:=Transform2D.IDENTITY,c:=Color.WHITE):
	var id = m.get_instance_id()
	if not catalog.has(id):
		catalog[id]=shapes.size()
		if m.has_meta("brush"):
			shapes.append(m.get_meta("brush"))
		else:
			# The two arenas bake indexed quads; the GDScript below has already computed all geometry.
			var raw = m.get_meta("raw")
			var p = raw[Mesh.ARRAY_VERTEX]
			var colors = raw[Mesh.ARRAY_COLOR]
			var uv = raw[Mesh.ARRAY_TEX_UV]
			var data = []
			for i in range(0,p.size(),4):
				var item := [pts(p.slice(i,i+4)),ink(colors[i]),ink(colors[i+2])]
				if uv!=null: item.append(pts(uv.slice(i,i+4)))
				data.append(item)
			shapes.append(data)
	out.append(["M",catalog[id],pts([pose.x,pose.y,pose.origin]),ink(c),"" if t==null else t.resource_path.trim_prefix("res://")])


