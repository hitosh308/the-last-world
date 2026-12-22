extends RefCounted

const Validation := preload("res://src/data/battle/battle_validation.gd")
const PATH := "res://data/battle/catalog.json"


static func load_catalog(path: String = PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"catalog": null, "error": Validation.error(
			"invalid_catalog", "Cannot open catalog: %s." % error_string(FileAccess.get_open_error()), path
		)}
	return parse(file.get_as_text())


static func parse(source: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(source) != OK:
		return {"catalog": null, "error": Validation.error(
			"invalid_catalog", "Invalid JSON on line %d: %s" % [json.get_error_line(), json.get_error_message()]
		)}
	return Validation.validate_catalog(json.data)


## The catalog must already have passed validation.
static func find_formation(catalog: Dictionary, kind: String, encounter_id: String) -> Variant:
	for id in catalog["formations"]:
		var formation: Dictionary = catalog["formations"][id]
		if formation["kind"] == kind and formation["encounter_id"] == encounter_id:
			return id
	return null
