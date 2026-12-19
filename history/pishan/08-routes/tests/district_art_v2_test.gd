extends SceneTree
const MAP := preload("res://maps/painted_map.tscn")
var failures := 0
var checks := 0
var map: Node2D
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	root.size = Vector2i(1280,720)
	map = MAP.instantiate()
	root.add_child(map)
	await frames(10)
	var art: Node2D = map.hd_art
	check(art.get_script().resource_path.ends_with("district_art.gd"), "shared patch loads district manager")
	for key in ["spawn","forge","bow","summit","soul","underworld_portal"]:
		map.active_region = "underworld" if key in ["soul","underworld_portal"] else "mountain"
		map.player.global_position = map.landmark_position(key)-Vector2(0,2)
		map.player.velocity = Vector2.ZERO
		map.player.reset_air_jumps()
		map.camera.reset_smoothing()
		await frames(120)
		var expected: String = {"spawn":"foothill","forge":"west","bow":"east","summit":"summit","soul":"underworld","underworld_portal":"underworld"}[key]
		check(art.current_district == expected, key+" district="+art.current_district)
		if art.current_district != expected:
			continue
		print("WEIGHTS ",key," ",art._weights," process_delta=",art.get_process_delta_time())
		check(float(art._weights.get(expected,0))>.99, key+" transition settles")
		check(map.player.is_on_floor() and map.standing_body()!=null,key+" grounded on original support")
		check(art.find_children("*","CollisionObject2D",true,false).is_empty(),key+" art has no collision objects")
		for config: Dictionary in art._renderer._layer_data:
			var metrics: Dictionary = art.get_layer_metrics(String(config.id))
			check(metrics.vertical_coverage,key+" "+String(config.id)+" vertical coverage")
			check(float(metrics.native_pixels_visible.x)>=1280*.95,key+" "+String(config.id)+" source resolution")
		check(art._props[expected].get_child_count()==art._config(expected).props.size(),key+" every configured prop is present")
		for prop: Sprite2D in art._props[expected].get_children():
			check(prop.z_index<map.player.z_index,key+" "+String(prop.name)+" behind actor")
			check(absf(prop.position.y+prop.texture.get_height()*prop.scale.y*.5-float(prop.get_meta("support_y_world")))<.1,key+" "+String(prop.name)+" bottom on support")
	# Selection around overlaps, fallbacks, and original region split.
	check(art.district_at("mountain",Vector2(7500,772.5))=="summit","summit overrides other districts")
	check(art.district_at("mountain",Vector2(7580,2422.5))=="foothill","central route uses foothill")
	check(art.district_at("underworld",Vector2(1000,4800))=="underworld","underworld follows gameplay region")
	print("DISTRICT_ART_V2 checks=%d failures=%d" % [checks,failures])
	map.queue_free()
	await process_frame
	quit(1 if failures else 0)
func check(value: bool,label: String) -> void:
	checks+=1
	if not value:
		failures+=1
		printerr("FAIL "+label)
func frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame
