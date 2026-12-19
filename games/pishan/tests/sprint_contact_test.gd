extends SceneTree
## Contact in the actual painted coordinate system. Read the alpha masks at
## run time so an accidental asset change cannot pass with a stale landmark.
const Player := preload("res://player.gd")
var errors := 0
var samples := 0
var sole := {}
var measured := 0.0
var air_min := INF
var air_max := 0.0
var peak_head := 0.0
var min_area := INF
var max_area := 0.0
var folded:=0
var seen:=0
var plane_peak:=0.0
var transitions:=0

func _inspect_mesh(mesh,tag:String)->void:
	mesh._project()
	var tri:PackedInt32Array=mesh.triangles
	var src:PackedVector2Array=mesh.points
	var dst:PackedVector2Array=mesh._vertices
	for i in range(0,tri.size(),3):
		var a:=tri[i]
		var b:=tri[i+1]
		var c:=tri[i+2]
		var d:float=(dst[b]-dst[a]).cross(dst[c]-dst[a])/(src[b]-src[a]).cross(src[c]-src[a])
		seen+=1
		if d<min_area:
			min_area=d
			if d<0.08:print("small triangle ",tag," ",src[a]," det=",d)
		max_area=maxf(max_area,d)
		if d<=0.0: folded+=1
		if src[a].y>=432.0:
			var centre:Vector2=(src[a]+src[b]+src[c])/3.0
			plane_peak=maxf(plane_peak,mesh.map_pixel(centre).distance_to((dst[a]+dst[b]+dst[c])/3.0))

func _initialize() -> void:
	call_deferred("_run")

func check(ok:bool, reason:String) -> void:
	if not ok:
		errors+=1
		if errors<=8: printerr("FAIL ",reason)

func _sole(ink) -> PackedVector2Array:
	if not sole.has(ink.sample):
		var img:Image=ink.texture.get_image()
		var points:=PackedVector2Array()
		for x in range(512):
			for y in range(511,329,-1):
				if img.get_pixel(x,y).a * 255.0 >= 96.0:
					points.append(Vector2(x+0.5,y+0.5))
					break
		sole[ink.sample]=points
	return sole[ink.sample]

func _local(ink, mesh, xy:Vector2)->Vector2:
	return mesh.map_pixel(xy) if mesh!=null and mesh.visible else ink.offset+xy

func _cross_breaks(ink, dir:int) -> void:
	# Check the same cel across changes of grade with the pelvis still
	# moving toward the previous tread. A relaxed standing pose misses this.
	for step in [0.0,0.148,0.288,0.53]:
		for grades in [[1.25,0.357],[-0.97,0.0],[0.0,1.2],[0.47,-0.47],[-1.08,-0.31]]:
			var start:float=grades[0]
			var end:float=grades[1]
			var ground:=Vector3(start*dir,absf(start)*15.0,start*dir)
			for tick in 14:
				ink.set_footing(ground,dir,1.0/60.0)
			for tick in 14:
				var left:=lerpf(start,end,clampf((tick-3)/4.0,0,1))
				var right:=lerpf(start,end,clampf(tick/4.0,0,1))
				if dir<0:
					var swap:=left
					left=-right
					right=-swap
				var support:=Vector3(left,15.0*maxf(maxf(left,-right),0.0),right)
				var last:Vector2=ink._run_hip
				ink.painted_phase=fposmod(step+tick*0.047,1.0)
				ink.set_footing(support,dir,1.0/60.0)
				ink.sync_pose()
				check(ink.painting=="sprint","wrong pose at slope transition")
				check(ink._run_hip.distance_to(last)<=11.001, "pelvis jumped at break %s→%s" % [last,ink._run_hip])
				var legs=ink.get_node_or_null("SlopeLegs")
				if legs!=null and legs.visible:
					_inspect_mesh(legs,"transition %s %d" % [grades,tick])
				transitions+=1

func _run():
	var hero:=CharacterBody2D.new()
	hero.set_script(Player)
	root.add_child(hero)
	hero.set_physics_process(false)
	hero.can_axe=true
	var rig=hero.hero_rig
	var ink=rig.ink
	var axe=hero.weapons_v2._axe_visual
	for dir in [-1,1]:
		hero.visual.scale.x=-dir*rig.WORLD_SCALE
		for g in [0.0,0.025,-0.025,0.16,-0.16,0.32,-0.32,0.46,-0.46,0.54,-0.54,
				0.65,-0.65,0.72,-0.72,0.85,-0.85,0.98,-0.98,1.2,-1.2,1.25,-1.25,1.27,-1.27]:
			var grade:float=g
			var depth:=absf(grade)*15.0
			var ground:=Vector3(grade,depth,grade)
			rig.reset_motion()
			for tick in range(12):
				ink.set_footing(ground,dir,1.0/60.0)
				rig.update_motion(true,dir*390.0,0,false,1.0/60.0)
			var last:=Vector2.INF
			for phase in range(17):
				ink.painted_phase=(phase%16+0.1)/16.0
				ink.set_footing(ground,dir,1.0/60.0)
				ink.sync_pose()
				check(ink.painting=="sprint" and ink.sample==(phase+4)%16,"lost stride")
				var mesh=ink.get_node_or_null("SlopeLegs")
				var floor_gap:=INF
				for pt in _sole(ink):
					var actual:Vector2=ink.to_global(_local(ink,mesh,pt))
					floor_gap=minf(floor_gap,depth+grade*actual.x-actual.y)
				var tag:="dir=%s slope=%s pose=%s gap=%.3f" % [dir,grade,ink.sample,floor_gap]
				var is_air:bool=ink.sample%8 in [2,3]
				if is_air:
					var normal_gap:=floor_gap/sqrt(1.0+grade*grade)
					air_min=minf(air_min,normal_gap)
					air_max=maxf(air_max,normal_gap)
					check(normal_gap>=3 and normal_gap<5, "lost flight "+tag)
				else:
					measured=maxf(measured,absf(floor_gap))
					check(absf(floor_gap)<=0.75,"contact "+tag)
				var current:Vector2=ink.to_global(_local(ink,mesh,Vector2(217,135)))
				if last.is_finite():
					peak_head=maxf(peak_head,current.distance_to(last))
					check(last.distance_to(current)<0.25,"torso pop "+tag)
				last=current
				var shaft=axe.grip_segment()
				check(shaft.size()==3,"missing axe "+tag)
				if shaft.size()==3:
					var pixel:Vector2=axe.ANCHORS.sprint[ink.sample]
					check(axe.to_global(shaft[1]).distance_to(ink.to_global(_local(ink,mesh,pixel)))<0.05,"axe drift "+tag)
				check(ink.visible and rig.sprite.self_modulate.a==0.0,"overlap "+tag)
				if mesh!=null:
					if mesh.visible: _inspect_mesh(mesh,tag)
					check((mesh.visible and ink.self_modulate.a==0) or (not mesh.visible and ink.self_modulate.a==1),"double silhouette "+tag)
					check(grade!=0.0 or not mesh.visible,"flat ground must use the original drawing")
				samples+=1
			rig.set_bow_pose(Vector2.RIGHT,0.8,true,false)
			var leg=ink.get_node_or_null("SlopeLegs")
			check((leg==null or not leg.visible) and ink.self_modulate.a>0.99 and ink.painting=="bow","leaked legs at bow")
			rig.set_bow_pose(Vector2.RIGHT,0,false,false)
			rig.update_motion(false,390.0*dir,-150.0,false,1.0/60)
			check((leg==null or not leg.visible) and ink.self_modulate.a>0.99 and ink.painting=="flight","leaked legs at jump")
		rig.reset_motion()
		for tick in 12:
			rig.update_motion(true,dir*390.0,0,false,1.0/60.0)
		_cross_breaks(ink,dir)
	check(sole.size()==16 and samples==850 and transitions==560,"sample coverage")
	print("TRANSITIONS ",transitions)
	print("FACES ",seen," ratio=",min_area,"..",max_area," folded=",folded," boot_error=",plane_peak)
	check(seen>0 and min_area>0.0 and plane_peak<0.001,"grid orientation or sole interpolation")
	hero.queue_free()
	await process_frame
	print("SPRINT_CONTACT samples=%d peak=%.4f flight=[%.3f,%.3f] head=%.4f errors=%d" % [samples,measured,air_min,air_max,peak_head,errors])
	quit(1 if errors else 0)
