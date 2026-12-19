extends RefCounted
## The same stone can be placed against a curved trail or a horizontal cavern
## platform. Its painted top is registered to the authored contact, not its
## rectangular image bounds. All mesh coordinates are in world pixels.
const SHEET := preload("res://maps/terrain_v2/moon_ledge.png")
const TOP: Array[float] = [86.0,394.0,687.0]
const GROUND: Array[float] = [133.0,440.0,748.0]
const BOTTOM: Array[float] = [318.0,665.0,956.0]
const SLATE := 0
const GREEN := 1
const JADE := 2
const CAVE_TINT := {
	"jade":Color("c3f5d9"),"dawn":Color(1.08,0.95,0.84),
	"kiln":Color(1.12,0.77,0.61),"abyss":Color("d2b6ff"),"heaven":Color("e1efff")
}

static func trail(parent: Node, source: PackedVector2Array, key: String, index:int, depth: float, tint:=Color.WHITE) -> void:
	if source.size()<2:return
	var line:=source.duplicate()
	if line[0].x>line[-1].x:line.reverse()
	var begin:=line[0].x
	var end:=line[-1].x
	if end-begin<1.0:return
	# Split long slopes into continuous short trapezoids. Sampling each
	# contact segment separately avoids diagonal texture bending on switchbacks.
	var seed_value:=absi(key.hash())
	var factor:=depth/(BOTTOM[index]-GROUND[index])
	var top:=(GROUND[index]-TOP[index])*factor
	var length:=0.0
	for i in range(1,line.size()):length+=line[i].distance_to(line[i-1])
	var repeat_count:=maxi(1,ceili(length/556.0))
	var span:=minf(1504.0,length/float(repeat_count)*3.24)
	var initial:=16.0+float(seed_value%997)/997.0*(1504.0-span)
	var flipped:=bool(seed_value%2==0)
	var travelled:=0.0
	var uv:=PackedVector2Array()
	var vertices:=PackedVector2Array()
	var colors:=PackedColorArray()
	for i in range(1,line.size()):
		var a:=line[i-1]
		var b:=line[i]
		var segment:=a.distance_to(b)
		if segment<=0.001:continue
		var cursor:=travelled
		var finish:=travelled+segment
		while cursor<finish-0.001:
			var f:=cursor*repeat_count/length
			var section:=floori(f+0.00001)
			var stop:=minf(finish,(section+1.0)*length/repeat_count)
			var p:=a.lerp(b,(cursor-travelled)/segment)
			var q:=a.lerp(b,(stop-travelled)/segment)
			var s:=clampf(f-section,0.0,1.0)
			var t:=clampf(stop*repeat_count/length-section,0.0,1.0)
			if bool(section%2) != flipped:
				s=1.0-s
				t=1.0-t
			var u:=initial+s*span
			var v:=initial+t*span
			var d:=Vector2.DOWN*depth
			var h:=Vector2.UP*top
			var high:=TOP[index]
			var low:=BOTTOM[index]
			vertices.append_array(PackedVector2Array([p+h,q+h,q+d,p+h,q+d,p+d]))
			uv.append_array(PackedVector2Array([Vector2(u,high),Vector2(v,high),Vector2(v,low),Vector2(u,high),Vector2(v,low),Vector2(u,low)]))
			var dark:=tint.darkened(0.28)
			colors.append_array(PackedColorArray([tint,tint,dark,tint,dark,dark]))
			cursor=stop
		travelled=finish
	if vertices.is_empty():return
	for i in uv.size():uv[i]/=SHEET.get_size()
	var buffers: Array=[]
	buffers.resize(Mesh.ARRAY_MAX)
	buffers[Mesh.ARRAY_VERTEX]=vertices
	buffers[Mesh.ARRAY_COLOR]=colors
	buffers[Mesh.ARRAY_TEX_UV]=uv
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,buffers)
	var ledge:=MeshInstance2D.new()
	ledge.name="PaintedRim_"+key
	ledge.texture=SHEET
	ledge.texture_repeat=CanvasItem.TEXTURE_REPEAT_DISABLED
	ledge.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ledge.mesh=mesh
	ledge.set_meta(&"footpath",line)
	ledge.set_meta(&"row",index)
	ledge.set_meta(&"depth",depth)
	parent.add_child(ledge)

# Each floating ledge is a complete painting, including two bevels and
# an underside. Register the middle of the narrow lit plane to y=0.
const ISLES := [
	preload("res://maps/lotus/slab_0.png"),preload("res://maps/lotus/slab_1.png"),
	preload("res://maps/lotus/slab_2.png"),preload("res://maps/lotus/slab_3.png"),
	preload("res://maps/lotus/slab_4.png"),preload("res://maps/lotus/slab_5.png")
]
const PLANE := [133.0,133.0,118.0,118.0,108.0,108.0]
const BOUNDS := [316.0,322.0,274.0,299.0,263.0,294.0]
const STYLES := {"jade":0,"dawn":5,"heaven":2,"abyss":3,"kiln":4}

static func cave(canvas: Node2D, size:Vector2, region:String, variant:int, small:bool, low_roof:=false) -> void:
	if small:
		var style:int=STYLES[region]
		if region=="jade" and variant%4==1:style=1
		if region=="dawn" and variant%4==1:style=0
		if region=="heaven" and variant%3==1:style=1
		var base:float=BOUNDS[style]-PLANE[style]
		var floor_y:float=PLANE[style]
		var width:=size.x/702.0
		var v:=minf(size.y*1.04/base, width*1.27)
		if low_roof:v=minf(v,32.0/base)
		var flipped:=bool((variant>>4)%2)
		var rect:=Rect2(-25.0*width,-34*v,(-1 if flipped else 1)*752.0*width,(base+34.0)*v)
		var shade:=Color("f2fcf1") if region=="jade" else Color.WHITE
		canvas.draw_texture_rect_region(ISLES[style],rect,Rect2(8,floor_y-34.0,752,base+34.0),shade)
		return
	var index:=GREEN if region=="jade" or region=="dawn" else (JADE if region=="abyss" else SLATE)
	if region=="jade" and variant%4==1:index=JADE
	if region=="heaven" and variant%3==1:index=JADE
	if region=="dawn" and variant%3==1:index=SLATE
	var height:=minf(minf(size.y*0.48,81.0),size.x*0.20)
	var v:=height/(BOTTOM[index]-GROUND[index])
	var up:=v*(GROUND[index]-TOP[index])
	var mirrored:=bool((variant>>4)%2)
	var source:=Rect2(0,TOP[index],1536,BOTTOM[index]-TOP[index])
	var width:=1536.0/1516.0*size.x
	var dest:=Rect2((size.x-width)*0.5,-up,-width if mirrored else width,up+height)
	canvas.draw_texture_rect_region(SHEET,dest,source,CAVE_TINT[region],false,true)
