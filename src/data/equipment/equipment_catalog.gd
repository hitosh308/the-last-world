extends "res://src/data/lynx/value_reader.gd"

const PATH := "res://data/equipment/catalog.json"
const MODIFIER_STATS := ["physical_attack", "physical_defense", "art_power", "art_resistance", "speed"]
const TYPES := ["weapon", "armor", "accessory"]
const RARITIES := ["common", "uncommon", "rare", "epic", "legendary"]
const DROP_SCALE := 100
const AFFIX_LIMIT := 0x3fffffff


static func load_catalog(jobs: Dictionary, enemies: Dictionary, path: String = PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"catalog": null, "error": Battle.error("invalid_catalog", "Cannot open equipment catalog.", path)}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {"catalog": null, "error": Battle.error("invalid_catalog", json.get_error_message(), path)}
	return validate(json.data, jobs, enemies)


static func validate(value: Variant, jobs: Dictionary, enemies: Dictionary) -> Dictionary:
	var reader := new("invalid_catalog")
	var catalog: Variant = value.duplicate(true) if value is Dictionary else value
	if reader._catalog(catalog, jobs, enemies):
		return {"catalog": catalog, "error": null}
	return {"catalog": null, "error": reader.problem}


func _catalog(catalog: Variant, jobs: Dictionary, enemies: Dictionary) -> bool:
	var sections := ["definitions", "affixes", "map_drops", "enemy_drops"]
	var keys := ["version"] + sections
	if not fields(catalog, keys, "equipment") or not version(catalog["version"], "equipment.version"):
		return false
	keep(catalog, keys)
	catalog["version"] = 1
	for section in sections:
		if not fields(catalog[section], [], section) or not ids(catalog[section].keys(), section):
			return false
	return (_affixes(catalog["affixes"])
		and _definitions(catalog["definitions"], catalog["affixes"], jobs)
		and _drop_tables(catalog["map_drops"], catalog["definitions"], "map_drops")
		and ids(catalog["enemy_drops"].keys(), "enemy_drops", enemies)
		and _drop_tables(catalog["enemy_drops"], catalog["definitions"], "enemy_drops"))


func _affixes(affixes: Dictionary) -> bool:
	var keys := ["label", "stat", "min", "max"]
	for affix_id in affixes:
		var row: Variant = affixes[affix_id]
		var path := "affixes.%s" % affix_id
		if (not fields(row, keys, path)
				or not known_id(row["stat"], MODIFIER_STATS, path + ".stat")
				or not integer(row["min"], path + ".min", -AFFIX_LIMIT, AFFIX_LIMIT)
				or not integer(row["max"], path + ".max", int(row["min"]), AFFIX_LIMIT)):
			return false
		if not row["label"] is String or row["label"].is_empty():
			return fail(path + ".label", "Expected a non-empty affix label.")
		keep(row, keys)
		row["min"] = int(row["min"])
		row["max"] = int(row["max"])
	return true


func _definitions(definitions: Dictionary, affixes: Dictionary, jobs: Dictionary) -> bool:
	var keys := ["label", "type", "rarity", "base_modifiers", "job_ids", "affix_ids"]
	for definition_id in definitions:
		var row: Variant = definitions[definition_id]
		var path := "definitions.%s" % definition_id
		if (not fields(row, keys, path)
				or not known_id(row["type"], TYPES, path + ".type")
				or not known_id(row["rarity"], RARITIES, path + ".rarity")
				or not counts(row["base_modifiers"], MODIFIER_STATS, path + ".base_modifiers", -MAX_AMOUNT)
				or not ids(row["job_ids"], path + ".job_ids", jobs)
				or not ids(row["affix_ids"], path + ".affix_ids", affixes)):
			return false
		if not row["label"] is String or row["label"].is_empty():
			return fail(path + ".label", "Expected a non-empty equipment label.")
		if (row["type"] == "weapon") == row["job_ids"].is_empty():
			return fail(path + ".job_ids", "Weapons need eligible jobs. Other types have no job restrictions.")
		keep(row, keys)
		normalize_counts(row["base_modifiers"])
	return true


func _drop_tables(tables: Dictionary, definitions: Dictionary, section: String) -> bool:
	for source_id in tables:
		var table: Variant = tables[source_id]
		var path := "%s.%s" % [section, source_id]
		if not counts(table, definitions, path, 1, DROP_SCALE):
			return false
		var total := 0
		for weight in table.values():
			total += int(weight)
			if total > DROP_SCALE:
				return fail(path, "Total drop weight exceeds %d." % DROP_SCALE)
		normalize_counts(table)
	return true
