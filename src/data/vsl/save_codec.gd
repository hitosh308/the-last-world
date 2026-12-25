extends RefCounted

const Data := preload("res://src/data/vsl/content_validation.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const MAX_BYTES := 1024 * 1024
const FORMAT := 1
const FIELDS := ["build_id", "format_version", "content_version", "generation", "state_revision",
	"encounter_serial", "checkpoint_id", "scenario_node_id", "flags", "completed_event_ids",
	"claimed_reward_ids", "map_deltas", "growth"]
const STATE_FIELDS := ["encounter_serial", "checkpoint_id", "scenario_node_id", "flags",
	"completed_event_ids", "claimed_reward_ids", "map_deltas", "growth"]
const LEDGERS := ["completed_event_ids", "claimed_reward_ids"]


# Godot's JSON parser accepts extensions such as trailing commas and rounds all numbers
# through double. Check the grammar and reject integer values that would round into range.
class EnvelopeJson:
	const TOKEN := r'\G[ \t\r\n]*(?:"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*+"|[\[\]{},:]|true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)'

	var valid := true
	var exact_integers := true
	var _source: String
	var _offset := 0
	var _token := ""
	var _lexer := RegEx.create_from_string(TOKEN)

	func parse(source: String) -> Variant:
		_source = source
		_next()
		var result: Variant = _value(0)
		valid = valid and _token.is_empty()
		for i in range(_offset, _source.length()):
			if _source.unicode_at(i) not in [9, 10, 13, 32]:
				valid = false
				break
		return result

	func _next() -> void:
		var found := _lexer.search(_source, _offset)
		if found == null:
			_token = ""
			return
		_token = found.get_string().strip_edges()
		_offset = found.get_end()

	func _value(depth: int) -> Variant:
		if depth > 64 or _token.is_empty():
			valid = false
			return null
		var token := _token
		_next()
		match token:
			"{": return _object(depth)
			"[": return _array(depth)
			"true": return true
			"false": return false
			"null": return null
			"}", "]", ",", ":":
				valid = false
				return null
		if token.begins_with('"'):
			return _string(token)
		return _number(token)

	func _object(depth: int) -> Dictionary:
		var entries := {}
		if _token == "}":
			_next()
			return entries
		while valid:
			if not _token.begins_with('"'):
				break
			var key := _string(_token)
			_next()
			if _token != ":" or entries.has(key):
				break
			_next()
			entries[key] = _value(depth + 1)
			if valid and _token == "}":
				_next()
				return entries
			if _token != ",":
				break
			_next()
		valid = false
		return {}

	func _array(depth: int) -> Array:
		var entries := []
		if _token == "]":
			_next()
			return entries
		while valid:
			entries.append(_value(depth + 1))
			if valid and _token == "]":
				_next()
				return entries
			if _token != ",":
				break
			_next()
		valid = false
		return []

	func _string(token: String) -> String:
		var parsed := JSON.new()
		if parsed.parse(token) != OK or not parsed.data is String:
			valid = false
			return ""
		return parsed.data

	func _number(token: String) -> Variant:
		var parts := token.to_lower().split("e", true, 1)
		var mantissa := parts[0].trim_prefix("-").split(".", true, 1)
		var fraction := mantissa[1] if mantissa.size() == 2 else ""
		var digits: String = mantissa[0] + fraction
		var first := 0
		while first < digits.length() and digits.unicode_at(first) == 48:
			first += 1
		if first == digits.length():
			return 0
		var last := digits.length()
		while digits.unicode_at(last - 1) == 48:
			last -= 1
		var exponent := 0
		if parts.size() == 2:
			var significant := parts[1].lstrip("+-0")
			exponent = MAX_BYTES * 2 if significant.length() > 7 else significant.to_int()
			if parts[1].begins_with("-"):
				exponent = -exponent
		var zeros := exponent - fraction.length() + digits.length() - last
		if zeros >= 0 and last - first + zeros <= 16:
			var amount := (digits.substr(first, last - first) + "0".repeat(zeros)).to_int()
			if amount <= Data.MAX_INT:
				return -amount if token.begins_with("-") else amount
		exact_integers = false
		return NAN


var _bundle: Dictionary


func _init(bundle: Dictionary) -> void:
	_bundle = bundle


func capture(slot: String, state: Dictionary) -> Dictionary:
	var checked := State.validate(state, _bundle)
	if checked["error"] != null:
		return failure("save_unavailable", "invalid_capture")
	var image: Dictionary = checked["value"]
	var checkpoint: Dictionary = _bundle["tables"]["checkpoints"][image["checkpoint_id"]]
	var permission := "allow_manual" if slot == "manual" else "autosave_on_reach"
	if not checkpoint[permission] or not State.at_checkpoint(image, _bundle):
		return failure("save_unavailable", "checkpoint_not_saveable")
	image["location"] = State.checkpoint_location(image["checkpoint_id"], _bundle)
	if State.validate_location(image["location"], image["map_deltas"], _bundle)["error"] != null:
		return failure("save_unavailable", "checkpoint_blocked")
	return {"status": "ok", "candidate": image, "error": null}


func encode(candidate: Dictionary, generation: int) -> Dictionary:
	var envelope := {"build_id": "vsl", "format_version": FORMAT,
		"content_version": int(_bundle["content_version"]), "generation": generation,
		"state_revision": candidate["revision"]}
	for key in STATE_FIELDS:
		envelope[key] = candidate[key]
	for key in LEDGERS:
		var ids: Array = candidate[key].keys()
		ids.sort()
		envelope[key] = ids
	var contents := JSON.stringify(envelope)
	var checked := decode(contents)
	if checked["status"] != "ok":
		return failure("save_unavailable", checked["reason"])
	return {"status": "ok", "text": contents, "error": null}


func decode(value: Variant) -> Dictionary:
	if value == null:
		return {"status": "empty", "reason": "missing", "error": null}
	if value is Dictionary:
		return failure("corrupt", "file_too_large")
	if not value is String:
		return failure("corrupt", "invalid_utf8")
	if value.to_utf8_buffer().size() > MAX_BYTES:
		return failure("corrupt", "file_too_large")
	var reader := EnvelopeJson.new()
	var doc: Variant = reader.parse(value)
	if not reader.valid or not doc is Dictionary:
		return failure("corrupt", "invalid_json")
	if not doc.get("build_id") is String:
		return failure("corrupt", "invalid_build_id")
	if doc["build_id"] != "vsl":
		return failure("wrong_build", "wrong_build")
	if not Data.integer(doc.get("format_version"), 1):
		return failure("corrupt", "invalid_format_version")
	if doc["format_version"] != FORMAT:
		return failure("unsupported_version", "unsupported_version")
	if not Data.integer(doc.get("content_version"), 1):
		return failure("corrupt", "invalid_content_version")
	if doc["content_version"] != _bundle["content_version"]:
		return failure("incompatible_content", "incompatible_content")
	if (not reader.exact_integers or doc.size() != FIELDS.size() or not doc.has_all(FIELDS)
			or not Data.integer(doc["generation"], 1)):
		return failure("corrupt", "invalid_envelope")
	var checkpoint: Variant = doc["checkpoint_id"]
	if not checkpoint is String or not _bundle["tables"]["checkpoints"].has(checkpoint):
		return failure("corrupt", "invalid_checkpoint")
	var candidate := {"revision": doc["state_revision"], "location": State.checkpoint_location(checkpoint, _bundle)}
	for key in STATE_FIELDS:
		candidate[key] = doc[key]
	for key in LEDGERS:
		var ids: Variant = doc[key]
		if not ids is Array:
			return failure("corrupt", "invalid_ledger")
		var ledger := {}
		for id in ids:
			if not id is String or ledger.has(id):
				return failure("corrupt", "invalid_ledger")
			ledger[id] = true
		candidate[key] = ledger
	var checked := State.validate(candidate, _bundle)
	if checked["error"] != null or checked["value"]["growth"] != candidate["growth"]:
		return failure("corrupt", "invalid_state")
	return {"status": "ok", "candidate": checked["value"], "generation": int(doc["generation"]), "error": null}


func select(pair: Dictionary) -> Dictionary:
	var primary := decode(pair["primary"])
	var backup := decode(pair["backup"])
	# Protect an opaque generation on either side from downgrade and overwrite.
	for entry in [primary, backup]:
		if entry["status"] in ["unsupported_version", "wrong_build", "incompatible_content"]:
			return entry
	if primary["status"] == "ok":
		if backup["status"] == "ok" and (backup["generation"] > primary["generation"]
				or (backup["generation"] == primary["generation"] and backup["candidate"] != primary["candidate"])):
			return failure("corrupt", "generation_order")
		return primary
	if backup["status"] == "ok":
		backup["status"] = "recovered"
		backup["recovery_reason"] = primary["reason"]
		return backup
	if primary["status"] == "empty" and backup["status"] == "empty":
		return primary
	var damaged := failure("corrupt", "no_valid_generation")
	damaged["primary_reason"] = primary["reason"]
	damaged["backup_reason"] = backup["reason"]
	return damaged


static func failure(status: String, reason: String) -> Dictionary:
	return {"status": status, "reason": reason, "error": Data.error(reason, "save", reason)}
