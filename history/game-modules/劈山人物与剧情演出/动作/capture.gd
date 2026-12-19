extends SceneTree

const Rig := preload("res://workshop.gd")
const State := preload("res://chapter_state.gd")
const Escape := preload("res://worker_evacuation.gd")
const Rhythm := preload("res://forge_rhythm.gd")

class Capture extends Node2D:
	var meshes: Array=[]
	var ids: Dictionary={}
	var parts: Array=[]
	func record_part(mesh: ArrayMesh, _texture: Variant, xf: Transform2D, tint: Color=Color.WHITE) -> void:
		var serial := mesh.get_instance_id()
		if not ids.has(serial):
			ids[serial]=meshes.size()
			meshes.append(mesh.get_meta("paint"))
		var part: Array=[ids[serial]]
		for v: Vector2 in [xf.x,xf.y,xf.origin]:
			part.append(snappedf(v.x,0.00001))
			part.append(snappedf(v.y,0.00001))
		if tint!=Color.WHITE: part.append(tint.to_html(true))
		parts.append(part)

func _initialize() -> void:
	var rig := Rig.new()
	var rec := Capture.new()
	var evac := Escape.new()
	var clips := {}
	for key: String in Rig.LENGTH:
		var frames: Array=[]
		for f: int in Rig.LENGTH[key]:
			var poses: Array=[]
			var cuts: Array=[]
			rec.parts=[]
			if key=="original":
				evac.begin()
				evac.advance(float(f)/Rig.FPS)
				for i: int in 3:
					var start: Vector2=evac.CAPTIVE[i]
					var safe: Vector2=evac.SAFE[i]
					var foot:=evac.foot_position(i,true)
					var phase:=clampf((evac.elapsed-i*evac.STAGGER)/evac.WALK_TIME,0.0,1.0)
					var stride:=clampf(absf(safe.x-start.x)*0.056,11.0,19.0)
					var face:=signf(safe.x-start.x)
					rec.record_part(rig._shadow,null,Transform2D(0.0,Vector2(foot.x,start.y)))
					rig._figure(rec,i,foot,start.y,face,phase,stride,float(f)/Rig.FPS)
					poses.append({"id":i,"foot":rig.pair(foot)})
					cuts.append(rec.parts.size())
			else:
				poses=rig.sample(rec,key,f)
				for k: int in rec.parts.size():
					if rec.parts[k][0]==0 and k!=0: cuts.append(k)
				cuts.append(rec.parts.size())
			if poses.size()!=cuts.size():
				push_error("Actor/mesh partition error "+key)
				quit(1)
				return
			frames.append([rec.parts,poses,cuts])
		clips[key]=frames
	var state := State.new()
	var meter := Rhythm.new()
	var route: Array=[]
	for step: Array in [["break_seal",""],["free_workers",""],["follow_aliang",""],["inspect_wedge",""],["take_beam",""],["install_beam","left"],["take_beam",""],["install_beam","right"],["take_wedge",""],["start_forge",""],["hammer","cold"],["hammer","hot"],["hammer","hot"],["hammer","hot"],["test_axe",""]]:
		var result:=state.act(step[0],step[1])
		var check := State.new()
		if not check.restore(result.state) or result.ok!=(step[1]!="cold"):
			push_error("State roundtrip error")
			quit(2)
			return
		route.append([step[0],step[1],result.ok,result.state.stage,result.message,result.state.hammer_hits])
	if not state.reward().chapter_completed or meter.record_strike(0.2) or not meter.record_strike(0.35) or not meter.record_strike(0.65) or meter.record_strike(0.7):
		push_error("Strike check failed")
		quit(3)
		return
	var payload := {"fps":Rig.FPS,"meshes":rec.meshes,"clips":clips,"chapter":route,"heat":[Rhythm.OPEN,Rhythm.CLOSE],"names":Rig.NAMES}
	var file := FileAccess.open("res://motion.js",FileAccess.WRITE)
	file.store_string("window.FORGE="+JSON.stringify(payload,"",false)+";\n")
	file.close()
	print("MOTION_OK clips=",clips.keys()," meshes=",rec.meshes.size()," actions=",route.size()," final=",state.stage)
	meter.free()
	rec.free()
	quit(0)
