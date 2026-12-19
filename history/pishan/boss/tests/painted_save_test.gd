extends SceneTree

const SAVE := preload("res://maps/painted_save.gd")
const TEST_PATH := "user://painted_save_test_isolated.json"
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if FileAccess.file_exists(TEST_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	_check(not SAVE.read_save(TEST_PATH).ok, "missing isolated file reports no progress")
	var data := {"progress": {"has_bow": true, "has_axe": false, "has_soul": true, "won": false}, "checkpoints": {"mountain": "summit", "underworld": "soul"}, "active_region": "underworld", "world_state": {"sealed_gate_open": true, "first_enemy_victory": 1}}
	_check(SAVE.write_save(data, TEST_PATH), "versioned campaign writes to test-only path")
	data.world_state.sealed_gate_open = false
	_check(SAVE.write_save(data, TEST_PATH), "atomic replacement updates an existing test save")
	var loaded := SAVE.read_save(TEST_PATH)
	_check(loaded.ok and loaded.data.active_region == "underworld" and loaded.data.checkpoints.underworld == "soul", "valid underworld location round-trips independently")
	_check(loaded.ok and loaded.data.world_state.sealed_gate_open == false and int(loaded.data.world_state.first_enemy_victory) == 1, "permanent world state round-trips")
	var raw := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	raw.store_string("{broken")
	raw.close()
	_check(not SAVE.read_save(TEST_PATH).ok, "corrupt JSON recovers as unavailable save")
	_check(not SAVE.write_save({"progress": {"has_bow": true}, "checkpoints": {}, "world_state": {}}, TEST_PATH), "missing progress fields fail validation")
	var cross_region := {"progress": data.progress, "checkpoints": {"mountain": "soul"}, "world_state": {}}
	_check(not SAVE.write_save(cross_region, TEST_PATH), "cross-region checkpoint key is rejected")
	var bad_version := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	bad_version.store_string(JSON.stringify({"version": 99, "progress": data.progress, "checkpoints": data.checkpoints, "active_region": "underworld", "world_state": {}}))
	bad_version.close()
	_check(not SAVE.read_save(TEST_PATH).ok, "unknown save version is rejected")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	print("PAINTED_SAVE_COUNTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		printerr("FAIL: " + message)
