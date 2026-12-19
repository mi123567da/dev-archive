extends SceneTree
const SCENE = preload("res://maps/painted_map.tscn")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var map = SCENE.instantiate()
	root.add_child(map)
	for frame in 15:
		await physics_frame
		await process_frame
	var layers := map.find_children("NaturalRoad_*", "Node2D", true, false)
	var closed_count := 0
	var underworld_layers := 0
	var bad_ownership := 0
	var altered_contact := 0
	var plants := 0
	var bad_plant := 0
	var kinds: Dictionary = {}
	for layer in layers:
		if not layer.is_visible_in_tree():
			continue
		closed_count += 1
		var id := String(layer.name).trim_prefix("NaturalRoad_")
		var body: StaticBody2D = map.bodies[id]
		if String(body.get_meta("region")) != "mountain":
			underworld_layers += 1
		if not layer.get_parent() is Polygon2D or not String(layer.get_parent().name).begins_with("TerrainSkin_"):
			bad_ownership += 1
		if layer.get_meta("contact_surface") != body.get_meta("platform_points"):
			altered_contact += 1
		for sprite in layer.find_children("NaturalPlant_*", "Sprite2D", true, false):
			plants += 1
			kinds[int(sprite.get_meta("natural_plant_kind"))] = true
			if sprite.z_index + layer.z_index + layer.get_parent().z_index >= map.player.z_index or not sprite.texture is AtlasTexture or sprite.texture.get_size().x * sprite.scale.x > 84.0:
				bad_plant += 1
	_check(closed_count >= 25 and closed_count < 100, "closed terrain shows 25 to 99 grass-earth road layers (found %d)" % closed_count)
	_check(underworld_layers == 0, "all underworld roads retain their original stone presentation")
	_check(bad_ownership == 0, "every natural road inherits the returned terrain skin's visibility")
	_check(altered_contact == 0, "all natural road contact points exactly match the existing platform metadata")
	_check(plants > 25 and kinds.size() == 4, "grass, ferns and both flower colors are used: plants=%d kinds=%d" % [plants, kinds.size()])
	_check(bad_plant == 0, "plants use bounded atlas sprites below the player layer")
	_check(map.bodies.repair_landing_000.get_child_count() == 1, "fresh foothill landing retains only its original thin collision")
	map.central_split.set_open(true)
	map._refresh_split_geometry()
	await process_frame
	var overlap := 0.0
	var open_layers := 0
	var leaked_closed_layers := 0
	for layer in layers:
		if not layer.is_visible_in_tree():
			continue
		if layer.get_meta("render_split_open", false) and int(layer.get_meta("split_band_count", 0)) > 0:
			open_layers += 1
		elif layer.get_parent() in map.central_split.closed_art:
			leaked_closed_layers += 1
		for band in layer.get_children():
			if band is Polygon2D and band.is_visible_in_tree():
				for piece in Geometry2D.intersect_polygons(band.polygon, map.central_split.cut):
					overlap += absf(_area(piece))
					var rock: Polygon2D = layer.get_parent()
					var rock_overlap := 0.0
					for rock_piece in Geometry2D.intersect_polygons(rock.polygon, map.central_split.cut):
						rock_overlap += absf(_area(rock_piece))
					print("CUT_DIAGNOSTIC layer=%s parent=%s band_overlap=%.3f rock_overlap=%.3f closed_art=%s" % [layer.name, rock.name, absf(_area(piece)), rock_overlap, rock in map.central_split.closed_art])
	_check(open_layers > 0, "opening the fissure activates clipped decorative grass bands")
	_check(leaked_closed_layers == 0, "closed natural skins disappear with the original closed rock")
	_check(overlap < 0.5, "visible grass-earth bands leave the open fissure clear: overlap=%.6f" % overlap)
	map.central_split.set_open(false)
	map._refresh_split_geometry()
	await process_frame
	var restored := 0
	for layer in layers:
		if layer.is_visible_in_tree():
			restored += 1
	_check(restored == closed_count, "resealing restores the original natural road count")
	map.queue_free()
	await process_frame
	await process_frame
	print("NATURAL_SURFACES checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _area(poly: PackedVector2Array) -> float:
	var area := 0.0
	for i in poly.size():
		area += poly[i].cross(poly[(i + 1) % poly.size()])
	return area * 0.5

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL " + message)
	else:
		print("PASS " + message)