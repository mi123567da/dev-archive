extends Node2D
## Paints the east ridge cues over the same surface points used by the map collision.

const ALTAR_ART := preload("res://maps/trail_design/old_archery_altar_art.gd")
const ART:=preload("res://maps/terrain_v2/ridge_prop.gd")

func configure(map_data: Dictionary) -> void:
	name = "EastRidgeLandmarks"
	z_index = 2
	var scale_factor := float(map_data.scale)
	for solid in map_data.solids:
		if String(solid.id).begins_with("repair_ridge_step_"):
			_hide_road_art(String(solid.id))
			var left := _world(solid.surface[0], scale_factor)
			var right := _world(solid.surface[-1], scale_factor)
			var center := (left + right) * 0.5
			ART.foot(self,center,right.distance_to(left)+4.0,27.0)
	var altar_art := ALTAR_ART.new()
	altar_art.name = "OldArcheryAltar"
	add_child(altar_art)
	for entry in map_data.east_ridge_markers:
		var marker := Node2D.new()
		marker.name = String(entry.id)
		marker.position = _world(entry.pos, scale_factor)
		add_child(marker)
		if marker.name == &"ForkSunstone":
			altar_art.add_fork(marker.position, String(entry.text))
		else:
			_add_sign(marker, String(entry.text), int(entry.ribbons))
	for route: Dictionary in map_data.main_route:
		if route.id != "central_to_east":
			continue
		for point: Dictionary in route.waypoints:
			match point.surface_id:
				"repair_landing_023":
					altar_art.add_waypost("EastAscent", _world(point.pos, scale_factor), "旧射坛 ↗")
				"repair_landing_025":
					altar_art.add_waypost("EastTurnWest", _world(point.pos, scale_factor), "↖ 旧射坛", -1)
				"repair_landing_026":
					altar_art.add_waypost("EastTurnEast", _world(point.pos, scale_factor), "旧射坛 ↗")
		break
	altar_art.add_altar(_world(map_data.landmarks.bow.pos, scale_factor))

func _hide_road_art(solid_id: String) -> void:
	# Use the thin painted stone above instead of the ordinary road's deep shelf.
	for child in get_parent().get_children():
		if child is CanvasItem and (child.name == "StoneSkin_" + solid_id or child.name == "RoadRim_" + solid_id or String(child.name).begins_with("TerrainSkin_%s_" % solid_id)):
			child.hide()

func _add_sign(marker:Node2D,text:String,ribbons:int) -> void:
	ART.flag(marker,Vector2(0,4),188.0+4*ribbons,-1)
	ART.signboard(marker,text,Vector2(0,-117),142,31,15)

func _world(point: Array, scale_factor: float) -> Vector2:
	return Vector2(point[0], point[1]) * scale_factor
