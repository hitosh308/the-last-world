extends RefCounted

const Catalog := preload("res://src/data/equipment/equipment_catalog.gd")
const MAX_SEED := 4294967295


## A detached candidate for one encounter. The caller freezes map, encounter ID and a
## dedicated loot seed at encounter start and reuses them for retries and return resends.
static func generate(catalog: Dictionary, encounter_id: String, map_id: String,
		enemy_ids: Array, loot_seed: int) -> Dictionary:
	var drops := {}
	_roll_source(drops, catalog, encounter_id, loot_seed, "map", map_id)
	var unique_enemies := {}
	for enemy_id in enemy_ids:
		unique_enemies[enemy_id] = true
	var sorted_ids := unique_enemies.keys()
	sorted_ids.sort()
	for enemy_id in sorted_ids:
		_roll_source(drops, catalog, encounter_id, loot_seed, "enemy", enemy_id)
	return drops


static func _roll_source(drops: Dictionary, catalog: Dictionary, encounter_id: String, loot_seed: int,
		source_type: String, source_id: String) -> void:
	var table: Dictionary = catalog[source_type + "_drops"].get(source_id, {})
	if table.is_empty():
		return
	# Source IDs keep enemy rolls independent of the map and any other enemy definitions.
	var key := JSON.stringify([encounter_id, source_type, source_id])
	var rng := RandomNumberGenerator.new()
	rng.seed = loot_seed ^ (key.hash() << 32)
	var definition_id := _pick(table, rng)
	if definition_id.is_empty():
		return
	var affixes := []
	var choices: Array = catalog["definitions"][definition_id]["affix_ids"]
	if not choices.is_empty():
		var affix_id: String = choices[rng.randi_range(0, choices.size() - 1)]
		var affix: Dictionary = catalog["affixes"][affix_id]
		var value := rng.randi_range(affix["min"], affix["max"])
		affixes.append({"id": affix_id, "value": value})
	var instance_id := "%s:equipment:%s:%s" % [encounter_id, source_type, source_id.uri_encode()]
	drops[instance_id] = {"definition_id": definition_id, "affixes": affixes}


static func _pick(table: Dictionary, rng: RandomNumberGenerator) -> String:
	var roll := rng.randi_range(1, Catalog.DROP_SCALE)
	var definition_ids := table.keys()
	definition_ids.sort()
	for definition_id in definition_ids:
		roll -= table[definition_id]
		if roll <= 0:
			return definition_id
	return ""
