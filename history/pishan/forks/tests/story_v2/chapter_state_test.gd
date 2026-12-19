extends SceneTree
const STATE := preload("res://story/chapter_v2/chapter_state.gd")
const STORE := preload("res://story/chapter_v2/chapter_store.gd")
const SAVE := preload("res://maps/painted_save.gd")
const TEST_PATH := "res://story/chapter_v2/.local/test-state.json"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var s := STATE.new()
	_check(STATE.valid(s.snapshot()), "new state is valid")
	_check(not s.act("take_wedge").ok, "cannot pull wedge before bracing")
	_check(not s.act("start_forge").ok and not s.act("test_axe").ok, "cannot skip forge or reward")
	for event in ["break_seal", "free_workers", "follow_aliang", "inspect_wedge"]:
		_check(s.act(event).ok, "ordered event: " + event)
		_roundtrip(s)
	_check(not s.act("free_workers").ok, "workers cannot be freed twice")
	_check(not s.act("install_beam", "left").ok, "empty hands cannot install support")
	_check(s.act("take_beam").ok, "take first timber")
	_roundtrip(s)
	_check(not s.act("take_beam").ok, "one timber per carry")
	_check(s.act("install_beam", "left").ok, "brace left side")
	_check(not s.act("take_wedge").ok, "one support is not enough")
	_roundtrip(s)
	_check(s.act("take_beam").ok, "take second timber")
	_check(not s.act("install_beam", "left").ok, "duplicate support rejected")
	_check(s.carrying, "rejected placement keeps timber")
	_check(not s.act("install_beam", "unknown").ok, "unknown support rejected")
	_check(s.act("install_beam", "right").ok and s.stage == "braced", "two unique supports enable wedge")
	_roundtrip(s)
	_check(s.act("take_wedge").ok, "safe extraction")
	_check(not s.act("take_wedge").ok, "wedge cannot duplicate")
	_check(s.act("start_forge").ok, "start forging after core delivery")
	var before := s.snapshot()
	_check(not s.act("hammer", "cold").ok and before == s.snapshot(), "cold blow loses no progress or materials")
	for index in 3:
		_check(s.act("hammer", "hot").ok, "hot hammer hit %d" % index)
		_roundtrip(s)
	_check(s.reward().has_axe and not s.reward().chapter_completed, "forged axe is distinct from trial completion")
	_check(not s.act("hammer", "hot").ok, "extra hits cannot duplicate reward")
	_check(s.act("test_axe").ok and s.reward().chapter_completed, "test rock finishes chapter")
	_check(not s.act("test_axe").ok, "completion is idempotent")
	_roundtrip(s)
	var invalid := s.snapshot()
	invalid.supports = []
	_check(not s.restore(invalid) and s.stage == "completed", "invalid restore preserves live state")
	invalid = s.snapshot()
	invalid.version = 99
	_check(not STATE.valid(invalid), "future schema rejected")
	invalid = s.snapshot()
	invalid.supports = ["left", "left"]
	_check(not STATE.valid(invalid), "duplicated persisted support rejected")
	invalid = s.snapshot()
	invalid.hammer_hits = 1.5
	_check(not STATE.valid(invalid), "fractional hit count rejected")
	_check(STORE.write_progress(TEST_PATH, s.snapshot()), "standalone progress writes")
	_check(STORE.read_progress(TEST_PATH).ok, "standalone progress reads")
	var fresh := STATE.new()
	_check(STORE.write_progress(TEST_PATH, fresh.snapshot()), "atomic replacement writes and preserves backup")
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	var recovered := STORE.read_progress(TEST_PATH)
	_check(recovered.ok and recovered.recovered and recovered.state.stage == "completed", "damaged primary falls back to valid backup")
	_check(not STORE.write_progress("res://project.godot/impossible.json", s.snapshot()), "unwritable target reports failure")
	var campaign := {"progress": {"has_bow": true, "has_axe": false, "has_soul": false, "won": false}, "checkpoints": {"mountain": "forge", "underworld": "underworld_portal"}, "active_region": "mountain", "world_state": {"untouched_foreign_key": 17, "chapter_v2_west_forge": s.snapshot()}}
	var campaign_path := "res://story/chapter_v2/.local/test-campaign.json"
	_check(SAVE.write_save(campaign, campaign_path), "existing campaign accepts chapter under world_state")
	var loaded := SAVE.read_save(campaign_path)
	_check(loaded.ok and loaded.data.world_state.untouched_foreign_key == 17 and STATE.valid(loaded.data.world_state.chapter_v2_west_forge), "campaign roundtrip preserves other modules and chapter")
	print("CHAPTER_STATE_COUNTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _roundtrip(s: RefCounted) -> void:
	var restored := STATE.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	_check(restored.restore(decoded) and restored.snapshot() == s.snapshot(), "restore at " + s.stage)

func _check(value: bool, label: String) -> void:
	checks += 1
	if value:
		print("PASS: " + label)
	else:
		failures += 1
		printerr("FAIL: " + label)
