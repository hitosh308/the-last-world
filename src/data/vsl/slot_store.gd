extends RefCounted

const Codec := preload("res://src/data/vsl/save_codec.gd")
const ROOT := "user://vsl"
const SLOTS := ["manual", "auto"]
const EMPTY := {"primary": null, "backup": null}

var _codec: Codec
var _root := ProjectSettings.globalize_path(ROOT)


func _init(codec: Codec) -> void:
	_codec = codec


func read(slot: String) -> Dictionary:
	if slot not in SLOTS:
		return Codec.failure("invalid_slot", "invalid_slot")
	var directory := DirAccess.open(_root)
	if directory == null:
		var parent := DirAccess.open(_root.get_base_dir())
		if parent != null and not parent.dir_exists(ROOT.get_file()) and not parent.file_exists(ROOT.get_file()):
			return {"status": "ok", "pair": EMPTY.duplicate(), "error": null}
		return _io("open_directory")
	var pair := {}
	for key in EMPTY:
		var name := _name(slot, key)
		var loaded := _read_file(directory, name)
		if loaded["status"] != "ok":
			return loaded
		pair[key] = loaded["value"]
	return {"status": "ok", "pair": pair, "error": null}


## Only one native writer process may use this directory. No operation yields mid-publish.
func commit(slot: String, expected: Dictionary, replacement: Dictionary) -> Dictionary:
	var current := read(slot)
	if current["status"] != "ok":
		return current
	if current["pair"] != expected:
		return Codec.failure("concurrent_write", "concurrent_write")
	if DirAccess.make_dir_recursive_absolute(_root) != OK:
		return _io("create_directory")
	var primary := _root.path_join(_name(slot, "primary"))
	var backup := _root.path_join(_name(slot, "backup"))
	var replace_backup: bool = expected["backup"] != replacement["backup"]
	for path in [primary, backup]:
		for suffix in [".stage", ".rollback"]:
			if _remove_if_present(path + suffix) != OK:
				return _io("clear_stage")
	if _stage(primary + ".stage", replacement["primary"]) != OK:
		return _io("stage_primary")
	if replace_backup and _stage(backup + ".stage", replacement["backup"]) != OK:
		return _io("stage_backup")
	# Check again after staging, before the first rename.
	current = read(slot)
	if current["status"] != "ok":
		return current
	if current["pair"] != expected:
		return Codec.failure("concurrent_write", "concurrent_write")

	if replace_backup:
		var previous := _publish(backup, expected["backup"] != null)
		if previous != OK:
			return _publish_failure(backup, previous, "publish_backup")
	var published := _publish(primary, expected["primary"] != null)
	if published != OK:
		var failure := _publish_failure(primary, published, "publish_primary")
		# Retain the new backup if the old primary cannot be put back.
		if failure["status"] == "unconfirmed":
			return failure
		if replace_backup and not _restore_backup(backup, expected["backup"] != null):
			return Codec.failure("unconfirmed", "rollback_backup")
		return failure

	var confirmed := read(slot)
	if confirmed["status"] != "ok" or confirmed["pair"] != replacement:
		return Codec.failure("unconfirmed", "verify_publish")
	for path in [primary, backup]:
		_remove_if_present(path + ".rollback")
	return {"status": "ok", "error": null}


# Windows' rename may remove a destination first. Move it aside explicitly so
# every rename here targets a vacant name and a failed move can be rolled back.
func _publish(path: String, has_previous: bool) -> Error:
	if has_previous:
		var retired := _rename(path, path + ".rollback")
		if retired != OK:
			return retired
	return _rename(path + ".stage", path)


func _publish_failure(path: String, err: Error, phase: String) -> Dictionary:
	if FileAccess.file_exists(path + ".rollback"):
		if _rename(path + ".rollback", path) != OK:
			return Codec.failure("unconfirmed", "rollback_generation")
	return _io(phase, err)


func _restore_backup(path: String, had_backup: bool) -> bool:
	if _remove_if_present(path) != OK:
		return false
	return not had_backup or _rename(path + ".rollback", path) == OK


func _stage(path: String, contents: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_buffer(contents.to_utf8_buffer())
	file.flush()
	var err := file.get_error()
	file.close()
	if not written or err != OK:
		return err if err != OK else ERR_FILE_CANT_WRITE
	var directory := DirAccess.open(_root)
	if directory == null:
		return ERR_FILE_CANT_READ
	var staged := _read_file(directory, path.get_file())
	if staged["status"] != "ok" or staged["value"] != contents or _codec.decode(staged["value"])["status"] != "ok":
		return ERR_FILE_CORRUPT
	return OK


func _rename(source: String, destination: String) -> Error:
	if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination):
		return ERR_ALREADY_EXISTS
	return DirAccess.rename_absolute(source, destination)


static func _remove_if_present(path: String) -> Error:
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path)
	return OK


static func _name(slot: String, key: String) -> String:
	return slot + (".bak.json" if key == "backup" else ".json")


static func _read_file(directory: DirAccess, name: String) -> Dictionary:
	if directory.dir_exists(name):
		return _io("path_is_directory")
	var file := FileAccess.open(directory.get_current_dir().path_join(name), FileAccess.READ)
	if file == null:
		var err := FileAccess.get_open_error()
		if err == ERR_FILE_NOT_FOUND and not directory.file_exists(name) and not directory.is_link(name):
			return {"status": "ok", "value": null}
		return _io("open_file", err)
	var length := file.get_length()
	if length > Codec.MAX_BYTES:
		return _read_oversize(file, length)
	var bytes := file.get_buffer(length)
	if bytes.size() != length or file.get_length() != length:
		return _io("read_file", file.get_error())
	file.close()
	var value: Variant = bytes
	if bytes.is_empty() or not bytes.has(0):
		var decoded := bytes.get_string_from_utf8()
		if decoded.to_utf8_buffer() == bytes:
			value = decoded
	return {"status": "ok", "value": value}


# Keep a bounded, byte-sensitive receipt for oversized native files. These files
# can be diagnosed and recovered from backup without bringing them into memory.
static func _read_oversize(file: FileAccess, length: int) -> Dictionary:
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK:
		return _io("read_file")
	var remaining := length
	while remaining > 0:
		var size := mini(remaining, 65536)
		var chunk := file.get_buffer(size)
		if chunk.size() != size or hash.update(chunk) != OK:
			return _io("read_file", file.get_error())
		remaining -= size
	if file.get_length() != length:
		return _io("read_file")
	file.close()
	return {"status": "ok", "value": {"bytes": length, "sha256": hash.finish().hex_encode()}}


static func _io(reason: String, err: Error = FAILED) -> Dictionary:
	var reply := Codec.failure("save_unavailable", reason)
	reply["io_error"] = err
	return reply
