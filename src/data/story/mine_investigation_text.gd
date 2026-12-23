extends RefCounted

const Story := preload("res://src/domain/story/mine_investigation.gd")
const PATH := "res://data/story/mine_investigation.json"

const _AFTER_ENTRY := "investigating_after_entry"


static func load_text(path: String = PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Cannot open %s (%s)." % [path, error_string(FileAccess.get_open_error())]}
	return parse(file.get_as_text())


static func parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"error": "Invalid JSON on line %d: %s" % [json.get_error_line(), json.get_error_message()]}
	if not json.data is Dictionary:
		return {"error": "Story text must be a JSON object."}
	var entries: Dictionary = json.data
	var keys := Story.STAGES + [_AFTER_ENTRY]
	if entries.size() != keys.size() or not entries.has_all(keys):
		return {"error": "Story text must contain the four stages and investigating_after_entry."}
	for key: String in keys:
		var entry: Variant = entries[key]
		if not entry is Dictionary or not _nonempty_text(entry.get("objective")):
			return {"error": "%s.objective must be non-empty text." % key}
		var lines: Variant = entry.get("mara_lines")
		if not lines is Array or lines.is_empty():
			return {"error": "%s.mara_lines must be a non-empty array." % key}
		for line: Variant in lines:
			if not _nonempty_text(line):
				return {"error": "%s.mara_lines must contain non-empty text." % key}
	return {"data": entries}


## Use validated text from load_text(). The selected dialogue can be edited by the caller.
static func for_progress(entries: Dictionary, stage: String, progress: Dictionary) -> Dictionary:
	var key := stage
	if stage == Story.INVESTIGATING and Story.is_mine_unlocked(progress):
		key = _AFTER_ENTRY
	var entry: Dictionary = entries.get(key, {})
	return entry.duplicate(true) if stage in Story.STAGES else {}


static func _nonempty_text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()
