extends SceneTree

const MANIFEST_PATH := "res://assets/map/mossy-cavern/art-manifest.json"
const ART_SCRIPT_PATH := "res://world_art.gd"
const ASSET_ROOT := "res://assets/map/mossy-cavern/"
const BIOMES := ["foothill", "summit", "underworld"]
const BIOME_ASSETS := ["rock-edge.png", "stone-fill.png", "column.png"]
const AUTHOR_RUNTIME_ASSETS := ["rock.png", "fern.png", "stalk.png"]
const EXPECTED_BIOME_FILES := [
	"foothill/rock-edge.png", "foothill/stone-fill.png", "foothill/column.png",
	"summit/rock-edge.png", "summit/stone-fill.png", "summit/column.png",
	"underworld/rock-edge.png", "underworld/stone-fill.png", "underworld/column.png",
]

var failures := 0
var checks_run := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var manifest := _read_json(MANIFEST_PATH)
	_check(not manifest.is_empty(), "world-art manifest parses")
	if manifest.is_empty():
		_finish()
		return
	_check(String(manifest.get("schema", "")) == "pishan.world_art.v2",
		"manifest identifies the current world-art contract")
	_check(String(manifest.get("artist", "")) == "Maaot"
		and String(manifest.get("pack", "")) == "Mossy Cavern"
		and not String(manifest.get("source_url", "")).is_empty(),
		"Maaot source pack remains explicitly attributed")
	_check(String(manifest.get("runtime_root", "")) == ASSET_ROOT,
		"manifest runtime root matches the loaded asset directory")
	for record_key in ["license_record", "original_archive"]:
		var record_path := String(manifest.get(record_key, ""))
		_check(not record_path.is_empty() and FileAccess.file_exists(ASSET_ROOT + record_path),
			"manifest %s resolves to a local source record" % record_key)
	var license_path := String(manifest.get("license_record", ""))
	if not license_path.is_empty() and FileAccess.file_exists(ASSET_ROOT + license_path):
		var license := FileAccess.get_file_as_string(ASSET_ROOT + license_path)
		_check(license.length() > 100 and license.to_lower().contains("commercial"),
			"source license record contains free and commercial project terms")

	_check(_verify_authored_runtime_assets(manifest),
		"runtime still uses attributed author-pack props with valid provenance")
	_verify_biome_variants(manifest)
	_verify_shader_and_runtime_wiring()
	await _verify_oct02_runtime(manifest)

	print("ART_GATE_COUNTS biomes=%d generated_runtime_assets=%d authored_runtime_assets=%d checks=%d failures=%d" % [
		BIOMES.size(), EXPECTED_BIOME_FILES.size(), AUTHOR_RUNTIME_ASSETS.size(), checks_run, failures])
	_finish()


func _verify_authored_runtime_assets(manifest: Dictionary) -> bool:
	var assets: Dictionary = manifest.get("runtime_assets", {})
	var art_script := FileAccess.get_file_as_string(ART_SCRIPT_PATH)
	var valid := true
	for asset_name in AUTHOR_RUNTIME_ASSETS:
		var asset_path: String = ASSET_ROOT + String(asset_name)
		var metadata: Variant = assets.get(asset_name, {})
		var exists := metadata is Dictionary and FileAccess.file_exists(asset_path)
		_check(exists, "attributed runtime prop is recorded and present: %s" % asset_name)
		if not exists:
			valid = false
			continue
		_check(not String(metadata.get("source", "")).is_empty(),
			"manifest records the source of %s" % asset_name)
		var texture := load(asset_path) as Texture2D
		_check(texture != null and texture.get_width() > 0 and texture.get_height() > 0,
			"Godot loads author-pack runtime prop %s" % asset_name)
		_check(art_script.contains(asset_name.trim_suffix(".png")),
			"runtime dressing references author-pack prop %s" % asset_name)
		valid = valid and texture != null
	return valid


func _verify_biome_variants(manifest: Dictionary) -> void:
	var variants: Dictionary = manifest.get("biome_variants", {})
	_check(String(variants.get("origin_type", "")).contains("AI-generated image"),
		"biome provenance identifies AI-generated source art")
	_check(String(variants.get("generation_prompt_status", "")).contains("not persisted")
		and String(variants.get("generation_prompt_status", "")).contains("paraphrase"),
		"manifest clearly marks that the original prompt was not retained")
	_check(String(variants.get("reconstruction_brief", "")).length() > 80,
		"manifest retains a useful reconstruction brief")
	_check(String(variants.get("source_asset_pixel_lineage", "")).contains("cannot be independently verified"),
		"manifest does not claim unverified pixel lineage from visual references")
	_check(String(variants.get("source_sha256", "")).length() == 64,
		"manifest records a SHA-256 for the source atlas")

	var source_relative := String(variants.get("source_image", ""))
	var source_path := ASSET_ROOT + source_relative
	_check(not source_relative.is_empty() and FileAccess.file_exists(source_path),
		"generated biome source atlas is retained locally")
	if FileAccess.file_exists(source_path):
		_check(FileAccess.get_sha256(ProjectSettings.globalize_path(source_path))
			== String(variants.get("source_sha256", "")),
			"source atlas matches its recorded SHA-256")

	var references: Array = variants.get("style_references", [])
	var has_mossy_reference := false
	var has_darkcave_reference := false
	for reference in references:
		if not reference is Dictionary:
			continue
		var role := String(reference.get("role", ""))
		if String(reference.get("pack", "")) == "Mossy Cavern":
			has_mossy_reference = role.contains("User-selected")
		if String(reference.get("pack", "")) == "DarkCave":
			has_darkcave_reference = role.contains("User-selected")
	_check(has_mossy_reference and has_darkcave_reference,
		"manifest distinguishes both user-selected visual references")

	var thresholds: Dictionary = variants.get("runtime_thresholds_world_y", {})
	_check(int(thresholds.get("summit_full_at_or_above", 0)) == -1650
		and int(thresholds.get("summit_blend_end", 0)) == -1150
		and int(thresholds.get("underworld_blend_start", 0)) == 750
		and int(thresholds.get("underworld_full_at", 0)) == 1150,
		"manifest records the current mountain-to-summit and underworld blend thresholds")

	var files: Dictionary = variants.get("files", {})
	_check(files.size() == EXPECTED_BIOME_FILES.size(),
		"manifest describes exactly nine biome runtime images")
	var seen_hashes: Dictionary = {}
	for relative_name in EXPECTED_BIOME_FILES:
		var entry: Variant = files.get(relative_name, {})
		_check(entry is Dictionary, "manifest includes %s" % relative_name)
		if not entry is Dictionary:
			continue
		var asset_path: String = ASSET_ROOT + "variants/biomes/" + String(relative_name)
		_check(String(entry.get("path", "")) == "variants/biomes/" + relative_name
			and FileAccess.file_exists(asset_path),
			"manifest path resolves to runtime image %s" % relative_name)
		if not FileAccess.file_exists(asset_path):
			continue
		var image := Image.new()
		var image_error := image.load(ProjectSettings.globalize_path(asset_path))
		var expected_size: Variant = entry.get("dimensions_px", [])
		var dimensions_match: bool = expected_size is Array and expected_size.size() == 2 \
			and image.get_width() == int(expected_size[0]) and image.get_height() == int(expected_size[1])
		_check(image_error == OK and dimensions_match,
			"runtime image decodes at its recorded dimensions: %s" % relative_name)
		var recorded_hash := String(entry.get("sha256", ""))
		var actual_hash := FileAccess.get_sha256(ProjectSettings.globalize_path(asset_path))
		_check(recorded_hash.length() == 64 and actual_hash == recorded_hash,
			"runtime image matches its recorded SHA-256: %s" % relative_name)
		seen_hashes[actual_hash] = true
		var crop: Variant = entry.get("source_crop_px", [])
		_check(crop is Array and crop.size() == 4 and int(crop[2]) > 0 and int(crop[3]) > 0
			and not String(entry.get("alpha_crop", "")).is_empty(),
			"manifest records crop and alpha handling for %s" % relative_name)
		var texture := load(asset_path) as Texture2D
		_check(texture != null and texture.get_width() > 0 and texture.get_height() > 0,
			"Godot imports and loads runtime biome image %s" % relative_name)
	_check(seen_hashes.size() == EXPECTED_BIOME_FILES.size(),
		"all nine biome runtime images have distinct content hashes")


func _verify_shader_and_runtime_wiring() -> void:
	var art_script := FileAccess.get_file_as_string(ART_SCRIPT_PATH)
	_check(not art_script.is_empty(), "runtime art helper source is readable")
	_check(art_script.contains("BIOME_ROOT := ASSET_ROOT + \"variants/biomes/\""),
		"runtime helper loads from the declared biome asset root")
	for biome in BIOMES:
		_check(art_script.contains("\"" + biome + "\""),
			"runtime helper selects the %s biome" % biome)
	for asset_name in BIOME_ASSETS:
		_check(art_script.contains("\"" + asset_name + "\""),
			"runtime helper loads biome %s images" % asset_name)
	_check(art_script.contains("_load_biome_texture")
		and art_script.contains("add_room_decor")
		and art_script.contains("for layer in 3"),
		"runtime applies biome terrain and props across three parallax layers")

	var shader_path := ASSET_ROOT + "terrain.gdshader"
	_check(FileAccess.file_exists(shader_path), "shared terrain shader source exists")
	var shader_text := FileAccess.get_file_as_string(shader_path) if FileAccess.file_exists(shader_path) else ""
	_check(shader_text.contains("summit_texture") and shader_text.contains("underworld_texture")
		and shader_text.contains("world_vertex.y") and shader_text.contains("smoothstep"),
		"terrain shader blends generated fills by world height")
	_check(shader_text.contains("smoothstep(-1650.0,-1150.0,world_vertex.y)")
		and shader_text.contains("smoothstep(750.0,1150.0,world_vertex.y)"),
		"terrain shader uses the manifest biome thresholds")
	_check(shader_text.contains("boundary_count") and shader_text.contains("fade"),
		"terrain shader shades rock faces against exposed boundaries")


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}


func _finish() -> void:
	if failures == 0:
		print("PASS: world-art provenance, nine biome images, runtime loading, and height-based blend")
		quit(0)
	else:
		printerr("FAIL: %d world-art gate check(s) failed" % failures)
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks_run += 1
	if condition:
		return
	failures += 1
	printerr("FAIL: " + message)

# Verify delivered assets and material instances, rather than source-function spelling.
func _verify_oct02_runtime(manifest: Dictionary) -> void:
	var upgrade: Dictionary = manifest.get("environment_upgrade_2026_10_02", {})
	_check(String(upgrade.get("origin_type", "")).contains("AI-generated through built-in image_gen") and String(upgrade.get("tool", "")) == "image_gen.imagegen built-in", "four Huashan props retain explicit built-in AI source attribution")
	var source_path: String = ASSET_ROOT + String(upgrade.get("source_image", ""))
	_check(FileAccess.file_exists(source_path) and FileAccess.get_sha256(ProjectSettings.globalize_path(source_path)) == upgrade.get("source_sha256", ""), "generated prop source sheet matches its retained SHA-256")
	var prompt_path: String = ASSET_ROOT + String(upgrade.get("prompt_path", ""))
	var exact_prompt := String(upgrade.get("exact_prompt", ""))
	_check(exact_prompt.length() > 100 and FileAccess.get_file_as_string(prompt_path).strip_edges() == exact_prompt.strip_edges(), "generated prop exact prompt is retained in its source record")
	var files: Dictionary = upgrade.get("files", {})
	_check(files.size() == 4, "new Huashan props are four separate assets, distinct from nine biome assets")
	var expected_paths := {}
	for kind in ["shrine", "incense", "bamboo", "soul-lantern"]:
		var entry: Dictionary = files.get(kind, {})
		var path: String = ASSET_ROOT + String(entry.get("path", ""))
		expected_paths[path] = kind
		var image := Image.new()
		var image_error := image.load(ProjectSettings.globalize_path(path))
		_check(image_error == OK, "new prop image decodes: %s" % kind)
		if image_error != OK:
			continue
		var dimensions: Array = entry.get("dimensions_px", [])
		_check(dimensions.size() == 2 and image.get_width() == int(dimensions[0]) and image.get_height() == int(dimensions[1]), "new prop dimensions match source record: %s" % kind)
		_check(FileAccess.get_sha256(ProjectSettings.globalize_path(path)) == entry.get("sha256", ""), "new prop SHA-256 matches source record: %s" % kind)
		image.convert(Image.FORMAT_RGBA8)
		var rgba := image.get_data()
		var transparent := 0
		var opaque := 0
		for offset in range(3, rgba.size(), 4):
			transparent += 1 if rgba[offset] == 0 else 0
			opaque += 1 if rgba[offset] == 255 else 0
		var clear_border := true
		for x in image.get_width():
			clear_border = clear_border and image.get_pixel(x, 0).a <= 0.06 and image.get_pixel(x, image.get_height() - 1).a <= 0.06
		for y in image.get_height():
			clear_border = clear_border and image.get_pixel(0, y).a <= 0.06 and image.get_pixel(image.get_width() - 1, y).a <= 0.06
		_check(transparent > 100 and opaque > 100 and clear_border and transparent == int(entry.get("transparent_pixels", -1)), "new prop has genuine retained alpha and clear crop edges: %s" % kind)
		_check(load(path) is Texture2D, "Godot loads the generated prop texture: %s" % kind)

	var packed: PackedScene = load("res://main.tscn")
	var map := packed.instantiate() as Node2D
	root.add_child(map)
	for frame in 4:
		await physics_frame
		await process_frame
	var counts := {}
	for sprite in map.find_children("*", "Sprite2D", true, false):
		if sprite.texture != null and expected_paths.has(sprite.texture.resource_path):
			var kind: String = expected_paths[sprite.texture.resource_path]
			counts[kind] = int(counts.get(kind, 0)) + 1
			_check(sprite.z_index < 0 or sprite.get_parent().z_index < 0, "generated %s instance remains behind actors" % kind)
			_check(sprite.get_parent().find_children("*", "CollisionShape2D", true, false).is_empty() and sprite.get_parent().find_children("*", "CollisionPolygon2D", true, false).is_empty(), "generated %s dressing has no collision geometry" % kind)
	for kind in files:
		_check(int(counts.get(kind, 0)) > 0, "runtime places at least one generated %s prop" % kind)

	var distance: Dictionary = upgrade.get("geometry_distance_data", {})
	var distance_path: String = ASSET_ROOT + String(distance.get("path", ""))
	var contract := _read_json(ASSET_ROOT + "huashan-oct02/distance-contract.json")
	var coordinate_arrays := []
	for solid in map.get("terrain_polygons"):
		var points := []
		for point in solid.polygon:
			points.append([point.x, point.y])
		coordinate_arrays.append(points)
	var current_geometry_hash := JSON.stringify(coordinate_arrays).sha256_text()
	_check(distance.get("world_geometry_sha256", "") == current_geometry_hash and contract.get("geometry_sha256", "") == current_geometry_hash, "distance-field manifest and contract match actual current collision geometry")
	_check(map.get_meta("art_global_distance_valid", false) and map.get_meta("art_geometry_hash", "") == current_geometry_hash, "runtime accepts the delivered field for the current geometry")
	_check(FileAccess.file_exists(distance_path) and FileAccess.get_sha256(ProjectSettings.globalize_path(distance_path)) == distance.get("sha256", ""), "distance data file matches its recorded SHA-256")
	_check(FileAccess.get_sha256(ProjectSettings.globalize_path(ASSET_ROOT + "huashan-oct02/frozen-geometry.json")) == distance.get("geometry_sha256", "") and FileAccess.get_file_as_string("res://terrain_geometry.gd").sha256_text() == distance.get("terrain_source_sha256", ""), "distance source export and terrain source retain their recorded fingerprints")
	var distance_texture := load(distance_path) as Texture2D
	var dimensions: Array = distance.get("dimensions_px", [])
	var origin: Array = distance.get("origin_world", [])
	var units := float(distance.get("world_units_per_pixel", 0.0))
	var bounds: Rect2 = preload("res://map_data.gd").WORLD_BOUNDS
	_check(distance_texture != null and dimensions.size() == 2 and distance_texture.get_width() == int(dimensions[0]) and distance_texture.get_height() == int(dimensions[1]), "Godot distance texture loads at recorded dimensions")
	_check(origin.size() == 2 and Vector2(origin[0], origin[1]) == bounds.position and units > 0.0 and dimensions.size() == 2 and float(dimensions[0]) * units >= bounds.size.x and float(dimensions[1]) * units >= bounds.size.y and float(dimensions[0]) * units < bounds.size.x + units * 2.0 and float(dimensions[1]) * units < bounds.size.y + units * 2.0, "distance data covers world bounds with only raster rounding margin")
	var material_count := 0
	var invalid_materials := 0
	for polygon in map.find_children("*", "Polygon2D", true, false):
		if polygon.material is ShaderMaterial and polygon.material.shader.resource_path == ASSET_ROOT + "terrain.gdshader":
			material_count += 1
			if polygon.material.get_shader_parameter("use_global_distance") != true or polygon.material.get_shader_parameter("global_distance_texture") != distance_texture:
				invalid_materials += 1
	_check(material_count > 20 and invalid_materials == 0, "all actual terrain materials bind the validated global distance texture")
	print("ART_OCT02_RUNTIME props=%s materials=%d geometry=%s" % [counts, material_count, current_geometry_hash])
	map.queue_free()
	await process_frame



