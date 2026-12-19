extends SceneTree

func _initialize() -> void:
	var geometry: Dictionary = preload("res://map_data.gd").world_geometry()
	var graph: Dictionary = geometry.room_graph
	var edges := 0
	var leaves := 0
	var junctions := 0
	var unseen := {}
	for key in graph:
		edges += graph[key].size()
		leaves += 1 if graph[key].size() == 1 else 0
		junctions += 1 if graph[key].size() >= 3 else 0
		unseen[key] = true
	var components := 0
	while not unseen.is_empty():
		components += 1
		var queue: Array = [unseen.keys()[0]]
		while not queue.is_empty():
			var key: String = queue.pop_back()
			if not unseen.has(key):
				continue
			unseen.erase(key)
			for neighbor in graph[key]:
				queue.append(neighbor)
	var loops := []
	for corridor in geometry.corridors:
		if String(corridor.id).ends_with("_loop"):
			var route: Dictionary = geometry.traversal_routes[corridor.id]
			var length := 0.0
			for index in range(route.points.size() - 1):
				length += route.points[index].distance_to(route.points[index + 1])
			loops.append({"id": corridor.id, "name": corridor.name, "region": corridor.region, "from": corridor.from, "to": corridor.to, "length_world_units": snappedf(length, 0.1)})
	var summary := {"rooms": geometry.rooms.size(), "corridors": geometry.corridors.size(), "graph_nodes": graph.size(), "graph_edges": edges / 2, "graph_components": components, "cycle_rank": edges / 2 - graph.size() + components, "dead_ends": leaves, "junctions": junctions, "named_loops": loops}
	var target := FileAccess.open("res://generatedpreviews/oct02-acceptance/map-graph-review.json", FileAccess.WRITE)
	target.store_string(JSON.stringify(summary, "\t"))
	print("MAP_REVIEW ", JSON.stringify(summary))
	if not FileAccess.file_exists("res://tests/checkpoint_recovery_test.gd.uid"):
		var uid := FileAccess.open("res://tests/checkpoint_recovery_test.gd.uid", FileAccess.WRITE)
		uid.store_string(ResourceUID.id_to_text(ResourceUID.create_id()) + "\n")
	quit()

