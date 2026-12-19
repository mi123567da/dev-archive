extends SceneTree

const HD_ART_SCRIPT := preload("res://maps/painted_hd_art.gd")
const TEST_MANIFEST_PATH := "user://painted_hd_art_test_manifest.json"
const TEST_IMAGE := "res://assets/map/painted-reference/huashan_reference.png"

var checks := 0
var failures := 0
var manager: Node2D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if FileAccess.file_exists(TEST_MANIFEST_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_MANIFEST_PATH))
	var texture := load(TEST_IMAGE) as Texture2D
	_check(texture != null, "the existing map image provides a real texture for test layers")
	if texture == null:
		_finish()
		return
	var natural_size := Vector2(texture.get_size())
	var manifest := {
		"default_region": "mountain",
		"regions": {
			"mountain": [
				{"id": "far", "image": TEST_IMAGE, "parallax": [0.10, 0.04], "display_size": [natural_size.x, natural_size.y], "anchor": [0.5, 0.5], "offset": [0, 0], "z": -90, "repeat_x": true, "repeat_mode": "mirror"},
				{"id": "foreground", "image": TEST_IMAGE, "parallax": [0.30, 0.10], "display_size": [natural_size.x, natural_size.y + 200.0], "anchor": [0.5, 1.0], "offset": [25, 40], "z": -20, "repeat_x": true, "repeat_mode": "repeat", "tint": [0.7, 0.8, 1.0, 0.6]}
			],
			"underworld": [
				{"id": "far", "image": TEST_IMAGE, "parallax": [0.12, 0.05], "display_size": [natural_size.x, natural_size.y], "anchor": [0.5, 0.5], "offset": [0, 0], "z": -90, "repeat_x": false}
			]
		}
	}
	var manifest_file := FileAccess.open(TEST_MANIFEST_PATH, FileAccess.WRITE)
	manifest_file.store_string(JSON.stringify(manifest))
	manifest_file.close()
	manager = HD_ART_SCRIPT.new()
	manager.manifest_path = "" # The test loads its isolated fixture explicitly.
	root.add_child(manager)
	_check(manager.load_manifest(TEST_MANIFEST_PATH), "manifest loader accepts both independently configured regions")
	_check(manager.set_region("mountain"), "mountain region builds its two configured art layers")
	var original_layer_instance: int = manager._layer_sprites[0][0].get_instance_id()
	_check(manager.set_region("mountain") and manager._layer_sprites[0][0].get_instance_id() == original_layer_instance, "setting the active region again keeps its existing sprites")
	manager.update_camera(Vector2(3000, 800), Vector2(1488, 850))
	await process_frame
	_check(manager.active_region == "mountain" and manager.get_child_count() == 6, "mountain art creates three view-covering plates per repeated layer")
	_check(manager._layer_sprites[0][0].z_index == -90 and manager._layer_sprites[1][0].z_index == -20, "configured z values preserve deterministic layer ordering")
	var far_metrics: Dictionary = manager.get_layer_metrics("far")
	_check(far_metrics.texture_size == natural_size and far_metrics.scale.is_equal_approx(Vector2.ONE), "display size and sprite scale match the source texture's real dimensions")
	_check(far_metrics.native_pixels_visible.x >= 1480.0, "camera sees nearly 1,500 native image pixels across the viewport")
	_check(far_metrics.sprite_count == 3 and far_metrics.repeat_x, "repeat_x reports a three-plate camera-width span")
	_check(far_metrics.repeat_mode == "mirror" and _flips_alternate(manager._layer_sprites[0]), "mirror mode alternates flipped neighboring plates")
	_check(manager.get_layer_metrics("foreground").repeat_mode == "repeat" and _all_unflipped(manager._layer_sprites[1]), "normal repeat mode remains unflipped")
	_check(manager.find_children("*", "CollisionObject2D", true, false).is_empty(), "background manager creates no collision objects")
	_check(not manager.is_physics_processing(), "background manager does not run a physics loop")

	var far_before: Vector2 = manager._layer_sprites[0][1].position
	var foreground_before: Vector2 = manager._layer_sprites[1][1].position
	var expected_foreground_y := 800.0 - 0.5 * (natural_size.y + 200.0 - 850.0) + 40.0
	_check(is_equal_approx(foreground_before.y, expected_foreground_y), "anchor bottom and offset place a layer relative to the viewport edge")
	manager.update_camera(Vector2(4000, 1000), Vector2(1488, 850))
	await process_frame
	var far_after: Vector2 = manager._layer_sprites[0][1].position
	var foreground_after: Vector2 = manager._layer_sprites[1][1].position
	_check(is_equal_approx(far_after.x - far_before.x, 900.0) and is_equal_approx(far_after.y - far_before.y, 192.0), "far layer tracks camera motion with its configured low parallax")
	_check(is_equal_approx(foreground_after.x - foreground_before.x, 700.0) and is_equal_approx(foreground_after.y - foreground_before.y, 180.0), "foreground uses its own independent parallax vector")
	manager.update_camera(Vector2(5000, 1000), Vector2(1800, 850))
	await process_frame
	_check(manager.get_layer_metrics("far").sprite_count == 4, "plate count expands when a wider camera viewport needs more repeats")
	_check(manager.get_child_count() == 8, "both layers expand their plate coverage together")
	var expected_tint := Color(0.7, 0.8, 1.0, 0.6)
	var all_tinted := true
	for sprite in manager._layer_sprites[1]:
		all_tinted = all_tinted and sprite.modulate.is_equal_approx(expected_tint)
	_check(all_tinted and manager.get_layer_metrics("foreground").tint.is_equal_approx(expected_tint), "tint applies consistently to the original and expanded sprite plates")
	_check(_flips_alternate(manager._layer_sprites[0]), "mirror alternation remains stable after plate count expands")
	manager.update_camera(Vector2(3000, 1000), Vector2(1800, 850))
	await process_frame
	var baseline_positions := _plate_positions(manager._layer_sprites[0])
	var baseline_flips := _plate_flips(manager._layer_sprites[0])
	manager.update_camera(Vector2(15000, 1000), Vector2(1800, 850))
	await process_frame
	_check(_covers_camera_width(manager._layer_sprites[0], 15000.0, 1800.0), "three or more mirror plates cover the camera after 12,000 world units of travel")
	_check(_flips_alternate(manager._layer_sprites[0]), "large horizontal travel preserves neighboring mirror alternation")
	manager.update_camera(Vector2(3000, 1000), Vector2(1800, 850))
	await process_frame
	_check(_positions_match(baseline_positions, _plate_positions(manager._layer_sprites[0])) and baseline_flips == _plate_flips(manager._layer_sprites[0]), "returning to the original camera center restores identical plate positions and flips")
	manager.update_camera(Vector2(5000, 13000), Vector2(1800, 850))
	await process_frame
	await process_frame
	var far_metrics_after_vertical_travel: Dictionary = manager.get_layer_metrics("far")
	_check(far_metrics_after_vertical_travel.vertical_coverage, "layer height remains sufficient to cover the viewport")
	_check(absf(far_metrics_after_vertical_travel.vertical_center_offset) <= 45.5 and absf(manager._layer_sprites[0][1].position.y - 13000.0) <= 45.5, "large vertical travel clamps parallax before the plate reveals a viewport edge")

	_check(manager.set_region("underworld"), "underworld region swaps to its independently defined layers")
	manager.update_camera(Vector2(8000, 1200), Vector2(1488, 850))
	await process_frame
	_check(manager.active_region == "underworld" and manager.get_child_count() == 1, "underworld region replaces rather than overlays mountain sprites")
	_check(manager.get_layer_metrics("far").image == TEST_IMAGE, "different regions may intentionally reuse the same source image")
	_check(manager._layer_sprites[0][0].z_index == -90, "reused image retains underworld layer depth configuration")

	if FileAccess.file_exists(TEST_MANIFEST_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_MANIFEST_PATH))
	_finish()

func _finish() -> void:
	print("PAINTED_HD_ART checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		printerr("FAIL: " + description)

func _flips_alternate(sprites: Array) -> bool:
	if sprites.size() < 2:
		return false
	for index in range(1, sprites.size()):
		if sprites[index - 1].flip_h == sprites[index].flip_h:
			return false
	return true

func _all_unflipped(sprites: Array) -> bool:
	for sprite in sprites:
		if sprite.flip_h:
			return false
	return true

func _covers_camera_width(sprites: Array, center_x: float, viewport_width: float) -> bool:
	var intervals: Array[Vector2] = []
	for sprite in sprites:
		var half_width: float = float(sprite.texture.get_width()) * sprite.scale.x * 0.5
		intervals.append(Vector2(sprite.position.x - half_width, sprite.position.x + half_width))
	intervals.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var covered_left := center_x - viewport_width * 0.5
	var covered_right := center_x + viewport_width * 0.5
	for interval in intervals:
		if interval.y < covered_left:
			continue
		if interval.x > covered_left + 0.01:
			return false
		covered_left = maxf(covered_left, interval.y)
		if covered_left >= covered_right:
			return true
	return false

func _plate_positions(sprites: Array) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for sprite in sprites:
		result.append(sprite.position)
	return result

func _plate_flips(sprites: Array) -> Array[bool]:
	var result: Array[bool] = []
	for sprite in sprites:
		result.append(sprite.flip_h)
	return result

func _positions_match(a: Array[Vector2], b: Array[Vector2]) -> bool:
	if a.size() != b.size():
		return false
	for index in range(a.size()):
		if not a[index].is_equal_approx(b[index]):
			return false
	return true
