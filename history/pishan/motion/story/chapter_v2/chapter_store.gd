extends RefCounted
const STATE := preload("res://story/chapter_v2/chapter_state.gd")

static func read_progress(path: String) -> Dictionary:
	var primary := _read_one(path)
	if primary.ok or primary.reason == "missing" and not FileAccess.file_exists(path + ".bak"):
		return primary
	var backup := _read_one(path + ".bak")
	if backup.ok:
		backup["recovered"] = true
		return backup
	return primary

static func _read_one(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "missing"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "reason": "unreadable"}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {"ok": false, "reason": "invalid"}
	var parsed: Variant = parser.data
	if not parsed is Dictionary or not STATE.valid(parsed):
		return {"ok": false, "reason": "invalid"}
	return {"ok": true, "reason": "", "state": parsed, "recovered": false}

static func write_progress(path: String, data: Dictionary) -> bool:
	if not STATE.valid(data):
		return false
	var absolute := ProjectSettings.globalize_path(path)
	if DirAccess.make_dir_recursive_absolute(absolute.get_base_dir()) != OK:
		return false
	var file := FileAccess.open(absolute + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return false
	# Keep the most recent valid file before atomically replacing the primary.
	if _read_one(absolute).ok and DirAccess.copy_absolute(absolute, absolute + ".bak") != OK:
		return false
	return DirAccess.rename_absolute(absolute + ".tmp", absolute) == OK
