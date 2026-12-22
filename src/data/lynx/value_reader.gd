extends RefCounted

const Battle := preload("res://src/data/battle/battle_validation.gd")
const MAX_AMOUNT := 9007199254740991

var problem: Variant
var code: String


func _init(error_code: String) -> void:
	code = error_code


func fail(path: String, message: String) -> bool:
	if problem == null:
		problem = Battle.error(code, message, path)
	return false


func fields(value: Variant, keys: Array, path: String) -> bool:
	if not value is Dictionary:
		return fail(path, "Expected an object.")
	for key in keys:
		if not value.has(key):
			return fail("%s.%s" % [path, key], "Missing required field.")
	return true


func version(value: Variant, path: String) -> bool:
	if not integer(value, path):
		return false
	if value != 1:
		problem = Battle.error("unsupported_version", "Expected version 1.", path)
		return false
	return true


func integer(value: Variant, path: String, low: int = 0, high: int = MAX_AMOUNT) -> bool:
	if value is float and is_finite(value) and absf(value) <= MAX_AMOUNT and value == floor(value):
		value = int(value)
	if value is int and value >= low and value <= high:
		return true
	return fail(path, "Expected an integer from %d to %d." % [low, high])


func id(value: Variant, path: String) -> bool:
	return Battle.is_id(value) or fail(path, "Expected a non-empty ID without whitespace.")


func known_id(value: Variant, known: Variant, path: String) -> bool:
	return id(value, path) and (known.has(value) or fail(path, "Unknown ID."))


func ids(values: Variant, path: String, known: Variant = null) -> bool:
	if not values is Array:
		return fail(path, "Expected an array of IDs.")
	var seen := {}
	for index in range(values.size()):
		var value: Variant = values[index]
		var field := "%s[%d]" % [path, index]
		if not id(value, field):
			return false
		if seen.has(value) or (known != null and not known.has(value)):
			return fail(field, "Duplicate or unknown ID.")
		seen[value] = true
	return true


func counts(values: Variant, known: Variant, path: String, low: int = 0, high: int = MAX_AMOUNT) -> bool:
	if not fields(values, [], path):
		return false
	for key in values:
		var field := "%s.%s" % [path, key]
		if not known_id(key, known, field) or not integer(values[key], field, low, high):
			return false
	return true


## Use only on a detached copy after checking the required fields.
func keep(value: Dictionary, keys: Array) -> void:
	for key in value.keys():
		if key not in keys:
			value.erase(key)


static func normalize_counts(values: Dictionary) -> void:
	for key in values:
		values[key] = int(values[key])


static func same_keys(values: Dictionary, keys: Array) -> bool:
	return values.size() == keys.size() and values.has_all(keys)
