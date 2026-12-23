extends RefCounted

const Snapshot := preload("res://src/data/save/snapshot.gd")

const ROOT := "user://proto-006"
const SLOTS := ["manual", "auto"]
const MAX_SLOT_BYTES := 1024 * 1024

var _snapshots: Snapshot
var _root: String


func _init(snapshots: Snapshot, directory: String = ROOT) -> void:
	_snapshots = snapshots
	_root = directory


func load_slot(slot: String, live_encounter_number: int = 0, to_town: bool = false) -> Dictionary:
	if slot not in SLOTS:
		return {"status": "invalid_slot"}
	var primary := _read(_root.path_join(slot + ".json"))
	var backup := _read(_root.path_join(slot + ".bak.json"))
	return _restore(_select(primary, backup), live_encounter_number, to_town)


## A browser slot supplies both UTF-8 JSON texts together. Null denotes a missing generation.
func load_slot_text(primary: Variant, backup: Variant, live_encounter_number: int, to_town: bool) -> Dictionary:
	return _restore(_select(_read_text(primary), _read_text(backup)), live_encounter_number, to_town)


## Prepare the replacement pair without publishing it. The browser commits it atomically.
func prepare_slot_text(captured: Dictionary, primary_text: Variant, backup_text: Variant) -> Dictionary:
	var checked := _check_capture(captured)
	if checked["status"] != "ok":
		return checked
	var primary := _read_text(primary_text)
	var backup := _read_text(backup_text)
	return _prepare_write(checked["snapshot"], primary, backup)


func _restore(selected: Dictionary, live_encounter_number: int, to_town: bool) -> Dictionary:
	if selected["status"] not in ["ok", "recovered"]:
		return selected
	var snapshot: Dictionary = selected["snapshot"]
	var restored := _snapshots.prepare_restore(snapshot, live_encounter_number, to_town)
	if restored["status"] != "ok":
		return restored
	return {
		"status": selected["status"], "generation": snapshot["generation"],
		"candidate": restored["candidate"], "recovery_reason": selected.get("recovery_reason"),
	}


## The caller serializes writes and supplies only an authorized, committed capture.
## On Web the caller must wait for a durable browser commit before reporting success.
func write_slot(slot: String, captured: Dictionary) -> Dictionary:
	if slot not in SLOTS:
		return {"status": "invalid_slot"}
	var checked := _check_capture(captured)
	if checked["status"] != "ok":
		return checked

	var primary_path := _root.path_join(slot + ".json")
	var backup_path := _root.path_join(slot + ".bak.json")
	var primary := _read(primary_path)
	var backup := _read(backup_path)
	var prepared := _prepare_write(checked["snapshot"], primary, backup)
	if prepared["status"] != "ready":
		return prepared
	if not DirAccess.dir_exists_absolute(_root):
		var mkdir_error := DirAccess.make_dir_recursive_absolute(_root)
		if mkdir_error != OK:
			return _unavailable("create_directory", mkdir_error)

	var stage := primary_path + ".stage"
	var err := _write_stage(stage, prepared["primary"])
	if err != OK:
		return _unavailable("stage_primary", err)

	if primary["status"] == "ok":
		# Keep the current primary in place while publishing its copy as the backup.
		var backup_stage := backup_path + ".stage"
		err = _write_stage(backup_stage, primary["text"])
		if err == OK:
			err = DirAccess.rename_absolute(backup_stage, backup_path)
		if err != OK:
			DirAccess.remove_absolute(stage)
			return _unavailable("publish_backup", err)

	err = DirAccess.rename_absolute(stage, primary_path)
	if err != OK:
		DirAccess.remove_absolute(stage)
		return _unavailable("publish_primary", err)
	return {"status": "staged" if OS.has_feature("web") else "saved", "generation": prepared["generation"]}


func _check_capture(captured: Dictionary) -> Dictionary:
	var snapshot := captured.duplicate(true)
	snapshot["generation"] = 1
	return _snapshots.validate_file(snapshot)


static func _prepare_write(snapshot: Dictionary, primary: Dictionary, backup: Dictionary) -> Dictionary:
	var previous := _select(primary, backup)
	if previous["status"] not in ["ok", "recovered", "empty"]:
		return previous
	var generation: int = previous.get("snapshot", {}).get("generation", 0) + 1
	if generation > Snapshot.MAX_COUNTER:
		return {"status": "save_unavailable", "reason": "generation_exhausted"}
	snapshot["generation"] = generation
	var source := JSON.stringify(snapshot)
	if source.to_utf8_buffer().size() > MAX_SLOT_BYTES:
		return _unavailable("stage_primary", ERR_FILE_CANT_WRITE)
	return {
		"status": "ready", "generation": generation, "primary": source,
		"backup": primary.get("text", backup.get("text")),
	}


func _read(path: String) -> Dictionary:
	if DirAccess.dir_exists_absolute(path):
		return _unavailable("path_is_directory", ERR_FILE_CANT_OPEN)
	if not FileAccess.file_exists(path):
		return {"status": "empty", "reason": "missing"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _unavailable("open", FileAccess.get_open_error())
	var length := file.get_length()
	if length > MAX_SLOT_BYTES:
		return {"status": "corrupt", "reason": "file_too_large"}
	var bytes := file.get_buffer(length)
	if bytes.size() != length:
		return _unavailable("read", file.get_error())
	return _decode(bytes.get_string_from_utf8())


func _read_text(source: Variant) -> Dictionary:
	if source == null:
		return {"status": "empty", "reason": "missing"}
	if not source is String:
		return {"status": "corrupt", "reason": "json"}
	if source.to_utf8_buffer().size() > MAX_SLOT_BYTES:
		return {"status": "corrupt", "reason": "file_too_large"}
	return _decode(source)


func _decode(source: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(source) != OK:
		return {"status": "corrupt", "reason": "json"}
	var checked := _snapshots.validate_file(json.data)
	if checked["status"] == "ok":
		checked["text"] = source
	return checked


static func _select(primary: Dictionary, backup: Dictionary) -> Dictionary:
	# A format this reader cannot interpret must never be mistaken for damage.
	for status in ["unsupported_version", "save_unavailable"]:
		for entry in [primary, backup]:
			if entry["status"] == status:
				return entry
	if primary["status"] == "ok":
		if backup["status"] == "ok":
			var current: Dictionary = primary["snapshot"]
			var older: Dictionary = backup["snapshot"]
			if older["generation"] > current["generation"] \
					or (older["generation"] == current["generation"] and older != current):
				return {"status": "corrupt", "reason": "generation_order"}
		return primary
	if backup["status"] == "ok":
		return {
			"status": "recovered", "snapshot": backup["snapshot"],
			"recovery_reason": primary["reason"],
		}
	if primary["status"] == "empty" and backup["status"] == "empty":
		return {"status": "empty", "reason": "missing"}
	return {"status": "corrupt", "reason": "no_valid_generation",
		"primary_reason": primary["reason"], "backup_reason": backup["reason"]}


func _write_stage(path: String, contents: String) -> Error:
	var bytes := contents.to_utf8_buffer()
	if bytes.size() > MAX_SLOT_BYTES:
		return ERR_FILE_CANT_WRITE
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_buffer(bytes)
	file.flush()
	var err := file.get_error()
	file.close()
	if not written:
		return ERR_FILE_CANT_WRITE
	if err != OK:
		return err
	var checked := _read(path)
	if checked["status"] != "ok" or checked["text"] != contents:
		return ERR_FILE_CANT_WRITE
	return OK


static func _unavailable(reason: String, err: Error) -> Dictionary:
	return {"status": "save_unavailable", "reason": reason, "io_error": err}
