extends "res://src/data/lynx/value_reader.gd"

const PATH := "res://data/lynx/growth_catalog.json"
const INITIAL_PATH := "res://data/lynx/initial.json"
const SECTIONS := ["characters", "species", "jobs", "evolutions", "protocols", "equipment_compatibility"]
const ROOT_FIELDS := ["version", "stages", "materials", "link_gauge_max", "sync_max"]
const JOB_LISTS := ["capabilities", "native_art_ids", "link_art_candidate_ids", "support_ids"]
const EQUIPMENT_FIELDS := ["label", "required_capabilities"]


static func load_catalog(battle_catalog: Dictionary, path: String = PATH) -> Dictionary:
	var read := _load_json(path, "invalid_catalog")
	if read["error"] != null:
		return {"catalog": null, "error": read["error"]}
	return validate(read["value"], battle_catalog)


## The initial data is validated against the party and catalogs by initialize_from_v1.
static func load_initial(path: String = INITIAL_PATH) -> Dictionary:
	var read := _load_json(path, "checkpoint_restore_failed")
	if read["error"] == null and not read["value"] is Dictionary:
		read["error"] = Battle.error("checkpoint_restore_failed", "Expected an initial data object.", path)
	return {"initial": read["value"] if read["error"] == null else null, "error": read["error"]}


static func _load_json(path: String, error_code: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"value": null, "error": Battle.error(error_code, "Cannot open JSON data.", path)}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {"value": null, "error": Battle.error(error_code, json.get_error_message(), path)}
	return {"value": json.data, "error": null}


## battle_catalog is the result of the v1 battle catalog loader or validator.
static func validate(value: Variant, battle_catalog: Dictionary) -> Dictionary:
	var reader := new("invalid_catalog")
	var catalog: Variant = value.duplicate(true) if value is Dictionary else value
	if reader._validate(catalog, battle_catalog):
		return {"catalog": catalog, "error": null}
	return {"catalog": null, "error": reader.problem}


func _validate(catalog: Variant, battle_catalog: Dictionary) -> bool:
	var keys := ROOT_FIELDS + SECTIONS
	if not fields(catalog, keys, "growth") or not version(catalog["version"], "growth.version"):
		return false
	keep(catalog, keys)
	for section in SECTIONS:
		if not fields(catalog[section], [], section) or not ids(catalog[section].keys(), section):
			return false
	for key in ["link_gauge_max", "sync_max"]:
		if not integer(catalog[key], key, 1):
			return false
		catalog[key] = int(catalog[key])
	catalog["version"] = 1
	return (ids(catalog["materials"], "materials") and _stages(catalog["stages"])
		and _characters(catalog["characters"], battle_catalog["characters"])
		and _jobs(catalog, battle_catalog["arts"]) and _species(catalog)
		and _evolutions(catalog) and _protocols(catalog, battle_catalog["arts"])
		and _equipment(catalog["equipment_compatibility"]))


func _stages(stages: Variant) -> bool:
	if not stages is Array or stages.is_empty():
		return fail("stages", "Expected at least one growth stage.")
	var previous_learning := -1
	var previous_capacity := -1
	for index in range(stages.size()):
		var stage: Variant = stages[index]
		var path := "stages[%d]" % index
		var keys := ["min_learning", "inherit_capacity"]
		if (not fields(stage, keys, path)
				or not integer(stage["min_learning"], path + ".min_learning", previous_learning + 1)
				or not integer(stage["inherit_capacity"], path + ".inherit_capacity", previous_capacity + 1)):
			return false
		if index == 0 and stage["min_learning"] != 0:
			return fail(path + ".min_learning", "The first stage must start at zero.")
		keep(stage, keys)
		normalize_counts(stage)
		previous_learning = stage["min_learning"]
		previous_capacity = stage["inherit_capacity"]
	return true


func _characters(definitions: Dictionary, battle_characters: Dictionary) -> bool:
	for character_id in definitions:
		var character: Variant = definitions[character_id]
		var path: String = "characters." + character_id
		var keys := ["level_exp", "growth_per_level"]
		if not known_id(character_id, battle_characters, path) or not fields(character, keys, path):
			return false
		var thresholds: Variant = character["level_exp"]
		if not thresholds is Array or thresholds.is_empty() or thresholds[0] != 0:
			return fail(path + ".level_exp", "Level thresholds must start at zero.")
		var previous := -1
		for index in range(thresholds.size()):
			if not integer(thresholds[index], path + ".level_exp[%d]" % index, previous + 1):
				return false
			previous = int(thresholds[index])
			thresholds[index] = previous
		if not _stats_delta(character["growth_per_level"], path + ".growth_per_level"):
			return false
		keep(character, keys)
		var base: Dictionary = battle_characters[character_id]
		if not integer(base["strength"], path + ".strength", 1):
			return false
		for stat in Battle.STATS:
			if not integer(base["stats"][stat], path + ".stats." + stat, 1 if stat == "max_hp" else 0):
				return false
	return true


func _jobs(catalog: Dictionary, arts: Dictionary) -> bool:
	var keys := ["name", "native_art_min_stage"] + JOB_LISTS
	for job_id in catalog["jobs"]:
		var job: Variant = catalog["jobs"][job_id]
		var path: String = "jobs." + job_id
		if not fields(job, keys, path):
			return false
		if not job["name"] is String:
			return fail(path + ".name", "Expected a job name.")
		for key in JOB_LISTS:
			if not ids(job[key], path + "." + key, arts if key == "native_art_ids" else null):
				return false
		var stages: Variant = job["native_art_min_stage"]
		if not counts(stages, job["native_art_ids"], path + ".native_art_min_stage", 0, catalog["stages"].size() - 1):
			return false
		if not same_keys(stages, job["native_art_ids"]):
			return fail(path + ".native_art_min_stage", "Every native art needs a stage.")
		keep(job, keys)
		normalize_counts(stages)
	return true


func _species(catalog: Dictionary) -> bool:
	var keys := ["name", "base_job_id", "stage_modifiers", "story_unique"]
	for species_id in catalog["species"]:
		var species: Variant = catalog["species"][species_id]
		var path: String = "species." + species_id
		if (not fields(species, keys, path)
				or not known_id(species["base_job_id"], catalog["jobs"], path + ".base_job_id")):
			return false
		if not species["name"] is String or not species["story_unique"] is bool:
			return fail(path, "Expected a species name and a story_unique flag.")
		var modifiers: Variant = species["stage_modifiers"]
		if not modifiers is Array or modifiers.size() != catalog["stages"].size():
			return fail(path + ".stage_modifiers", "Expected one modifier per stage.")
		for index in range(modifiers.size()):
			if not _stats_delta(modifiers[index], path + ".stage_modifiers[%d]" % index):
				return false
		keep(species, keys)
	return true


func _evolutions(catalog: Dictionary) -> bool:
	var keys := ["species_id", "job_id", "stage", "min_learning", "material_cost"]
	for evolution_id in catalog["evolutions"]:
		var evolution: Variant = catalog["evolutions"][evolution_id]
		var path: String = "evolutions." + evolution_id
		if (not fields(evolution, keys, path)
				or not known_id(evolution["species_id"], catalog["species"], path + ".species_id")
				or not known_id(evolution["job_id"], catalog["jobs"], path + ".job_id")
				or not integer(evolution["stage"], path + ".stage", 1, catalog["stages"].size() - 1)
				or not counts(evolution["material_cost"], catalog["materials"], path + ".material_cost", 1)):
			return false
		var stage := int(evolution["stage"])
		if not integer(evolution["min_learning"], path + ".min_learning", catalog["stages"][stage]["min_learning"]):
			return false
		keep(evolution, keys)
		evolution["stage"] = stage
		evolution["min_learning"] = int(evolution["min_learning"])
		normalize_counts(evolution["material_cost"])
	return true


func _protocols(catalog: Dictionary, arts: Dictionary) -> bool:
	var keys := ["source_species_ids", "required_capabilities", "victories_required", "capacity_cost"]
	for art_id in catalog["protocols"]:
		var protocol: Variant = catalog["protocols"][art_id]
		var path: String = "protocols." + art_id
		if (not known_id(art_id, arts, path) or not fields(protocol, keys, path)
				or not ids(protocol["source_species_ids"], path + ".source_species_ids", catalog["species"])
				or not ids(protocol["required_capabilities"], path + ".required_capabilities")
				or not integer(protocol["victories_required"], path + ".victories_required", 1)
				or not integer(protocol["capacity_cost"], path + ".capacity_cost", 1)):
			return false
		if protocol["source_species_ids"].is_empty():
			return fail(path + ".source_species_ids", "Expected at least one source species.")
		keep(protocol, keys)
		protocol["victories_required"] = int(protocol["victories_required"])
		protocol["capacity_cost"] = int(protocol["capacity_cost"])
	return true


func _equipment(definitions: Dictionary) -> bool:
	for item_id in definitions:
		var item: Variant = definitions[item_id]
		var path: String = "equipment_compatibility." + item_id
		if not fields(item, EQUIPMENT_FIELDS, path) or not ids(item["required_capabilities"], path + ".required_capabilities"):
			return false
		if not item["label"] is String:
			return fail(path + ".label", "Expected an equipment label.")
		keep(item, EQUIPMENT_FIELDS)
	return true


func _stats_delta(value: Variant, path: String) -> bool:
	if not counts(value, Battle.STATS, path, -MAX_AMOUNT):
		return false
	normalize_counts(value)
	return true
