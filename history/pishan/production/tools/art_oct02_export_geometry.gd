extends SceneTree
func _initialize() -> void:
	var geo: Dictionary = load("res://map_data.gd").world_geometry()
	var data: Dictionary = {"solids":[],"rooms":[],"corridors":[]}
	for solid in geo.terrain_polygons:
		var points: Array = []
		for p in solid.polygon: points.append([p.x,p.y])
		data.solids.append(points)
	for room in geo.rooms:
		var points: Array = []
		for p in room.floor_points: points.append([p.x,p.y])
		data.rooms.append({"id":room.id,"region":room.region,"points":points,"decor":[room.decor_position.x,room.decor_position.y]})
	for corridor in geo.corridors:
		var points: Array = []
		for p in corridor.get("floor_points",PackedVector2Array()):points.append([p.x,p.y])
		data.corridors.append({"id":corridor.id,"region":corridor.region,"kind":corridor.kind,"points":points})
	data["geometry_sha256"] = JSON.stringify(data.solids).sha256_text()
	data["terrain_source_sha256"] = FileAccess.get_file_as_string("res://terrain_geometry.gd").sha256_text()
	var f:=FileAccess.open("res://assets/map/mossy-cavern/huashan-oct02/frozen-geometry.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	quit()

