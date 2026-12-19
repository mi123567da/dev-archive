extends RefCounted
## Versioned, isolated campaign save helpers. Tests always pass their own path.

const SAVE_VERSION := 1
const DEFAULT_PATH := "user://pishan_campaign_v1.json"
const REGION_LANDMARKS := {
	"mountain": ["spawn", "bow", "forge", "mother_mid", "summit", "upper_portal"],
	"underworld": ["underworld_portal", "soul"]
}

static func read_save(path: String = DEFAULT_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "missing"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "reason": "unreadable"}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {"ok": false, "reason": "invalid"}
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		return {"ok": false, "reason": "invalid"}
	var version: Variant = parsed.get("version")
	# JSON numbers can be floats. Compare the value without truncating it.
	if not (version is int or version is float) or version != SAVE_VERSION:
		return {"ok": false, "reason": "invalid"}
	var progress: Variant = parsed.get("progress")
	var checkpoints: Variant = parsed.get("checkpoints")
	var world_state: Variant = parsed.get("world_state")
	var active_region: Variant = parsed.get("active_region", "mountain")
	if not progress is Dictionary or not checkpoints is Dictionary or not world_state is Dictionary or not active_region is String or not REGION_LANDMARKS.has(active_region):
		return {"ok": false, "reason": "invalid"}
	for flag in ["has_bow", "has_axe", "has_soul", "won"]:
		if not progress.has(flag) or not progress[flag] is bool:
			return {"ok": false, "reason": "invalid"}
	for region in checkpoints:
		if not REGION_LANDMARKS.has(region) or not checkpoints[region] is String or checkpoints[region] not in REGION_LANDMARKS[region]:
			return {"ok": false, "reason": "invalid"}
	return {"ok": true, "data": {"progress": progress.duplicate(true), "checkpoints": checkpoints.duplicate(true), "active_region": active_region, "world_state": world_state.duplicate(true)}}

static func write_save(data: Dictionary, path: String = DEFAULT_PATH) -> bool:
	var payload := {"version": SAVE_VERSION, "progress": data.get("progress", {}), "checkpoints": data.get("checkpoints", {}), "active_region": data.get("active_region", "mountain"), "world_state": data.get("world_state", {})}
	if not _valid_payload(payload):
		return false
	var absolute := ProjectSettings.globalize_path(path)
	var temp_path := absolute + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.flush()
	if file.get_error() != OK:
		file.close()
		DirAccess.remove_absolute(temp_path)
		return false
	file.close()
	return DirAccess.rename_absolute(temp_path, absolute) == OK

static func _valid_payload(payload: Dictionary) -> bool:
	if int(payload.version) != SAVE_VERSION or not payload.progress is Dictionary or not payload.checkpoints is Dictionary or not payload.world_state is Dictionary or not REGION_LANDMARKS.has(payload.get("active_region", "mountain")):
		return false
	for flag in ["has_bow", "has_axe", "has_soul", "won"]:
		if not payload.progress.has(flag) or not payload.progress[flag] is bool:
			return false
	for region in payload.checkpoints:
		if not REGION_LANDMARKS.has(region) or not payload.checkpoints[region] is String or payload.checkpoints[region] not in REGION_LANDMARKS[region]:
			return false
	return true
