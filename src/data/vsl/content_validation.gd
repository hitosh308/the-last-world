extends RefCounted

const Battle := preload("res://src/data/battle/battle_catalog.gd")
const EquipmentState := preload("res://src/data/equipment/equipment_state.gd")
const GrowthState := preload("res://src/data/lynx/growth_state.gd")
const Loadout := preload("res://src/domain/equipment/loadout.gd")

const BUILD_ID := "vsl"
const SCHEMA_VERSION := 1
const MAX_INT := 9007199254740991
const DIRECTIONS := ["north", "east", "south", "west"]
const IMAGE_KINDS := ["actor_sprite", "tileset", "map_object", "portrait", "cg",
	"battle_sprite", "battle_background", "equipment_icon", "effect_texture"]
const MANIFEST := {
	"schema_version": "int", "content_version": "positive", "build_id": "text", "locale": "text",
	"entry_checkpoint_id": "id", "initial_party_preset_id": "id", "initial_scenario_node_id": "id",
	"tables": "object", "catalogs": "object",
}
const CATALOG_PATHS := {
	"battle": "path", "lynx_rules": "path", "growth": "path", "equipment": "path",
	"growth_initial?": "path",
}
const SCHEMAS := {
	"maps": {"label": "string", "width_cells": "positive", "height_cells": "positive",
		"terrain_layers": "layers", "collision": "array", "spawns": "spawns",
		"placements": "placements", "state_targets": "state_targets",
		"encounter_table_id?": "id", "encounter_cells?": "nonempty_array", "bgm_asset_id?": "id"},
	"characters": {"name": "string", "battle_character_id": "key", "growth_character_id": "key",
		"sprite_asset_id": "id", "portrait_asset_id?": "id", "battle_sprite_asset_id?": "id"},
	"npcs": {"name": "string", "sprite_asset_id": "id", "character_id?": "id"},
	"lynxes": {"species_id": "key", "sprite_asset_id?": "id", "battle_sprite_asset_id?": "id"},
	"events": {"map_id": "id", "trigger": "object", "priority": "int", "conditions": "array",
		"repeat": ["once", "repeatable"], "steps": "nonempty_array"},
	"dialogues": {"locale": "text", "pages": "nonempty_array"},
	"enemies": {"battle_enemy_id": "key", "battle_sprite_asset_id?": "id", "fx_cue_id?": "id"},
	"encounters": {"kind": ["random", "fixed"], "formation_id": "key", "fixed_placement_id?": "id",
		"background_asset_id?": "id", "bgm_asset_id?": "id", "intro_cue_id?": "id"},
	"encounter_tables": {"encounter_ids": "nonempty_array", "interval_cells": "number",
		"chance": "number", "entry_grace_cells": "number"},
	"equipment": {"catalog_equipment_id": "key", "icon_asset_id?": "id"},
	"arts": {"kind": ["normal", "link"], "catalog_art_id": "key", "fx_cue_id?": "id", "se_asset_id?": "id"},
	"assets": {"kind": IMAGE_KINDS + ["bgm", "se", "font"], "res_path": "path",
		"spec_version": "positive", "revision": "positive", "rights_ref": "text",
		"size_px?": "positive_pair", "frames?": "frames", "clips?": "clips",
		"default_frame_id?": "id", "caption?": "string", "loop?": "bool", "fallback_font_id?": "id",
		"portrait_character_id?": "id"},
	"cues": {"kind": ["visual", "audio", "combined"], "duration_ms": "positive",
		"visual_asset_id?": "id", "se_asset_id?": "id", "clip_id?": "id"},
	"checkpoints": {"map_id": "id", "spawn_id": "id", "conditions": "array",
		"allow_manual": "bool", "autosave_on_reach": "bool"},
	"party_presets": {"kind": ["initial", "join"], "members": "members", "inventory": "object",
		"equipment": "equipment_instances", "allow_slot_fallback?": "bool"},
	"scenario_nodes": {"label?": "string"},
	"flag_defs": {"type": ["bool", "int", "enum"], "default": "any", "min?": "int", "max?": "int", "values?": "nonempty_array"},
	"rewards": {"item_counts": "object", "equipment": "equipment_instances"},
}
const NESTED := {
	"layers": {"id": "id", "tileset_asset_id": "id", "tiles": "array"},
	"spawns": {"id": "id", "cell": "cell", "facing": DIRECTIONS},
	"placements": {"id": "id", "cell": "cell", "kind": ["npc", "object", "activation"],
		"facing?": DIRECTIONS, "npc_id?": "id", "asset_id?": "id"},
	"state_targets": {"id": "id", "default_variant_id": "id", "variants": "variants"},
	"variants": {"id": "id", "placement_overrides": "placement_overrides", "collision_overrides": "collision_overrides"},
	"placement_overrides": {"placement_id": "id", "enabled?": "bool", "cell?": "cell",
		"facing?": DIRECTIONS, "asset_id?": "id"},
	"collision_overrides": {"cell": "cell", "blocked": "bool"},
	"frames": {"id": "id", "rect_px": "rectangle", "anchor_px?": "pair"},
	"clips": {"id": "id", "frames": "nonempty_array", "loop": "bool"},
	"members": {"unit_id": "id", "character_id": "id", "lynx_instance_id": "id", "lynx_id": "id",
		"exp": "natural", "hp": "natural", "ap": "natural", "active_slot": "slot", "equipment_slots": "object"},
	"equipment_instances": {"instance_id": "id", "equipment_id": "id", "affixes": "affixes"},
	"affixes": {"id": "key", "value": "int"},
}
const TRIGGERS := {"interact": {"source_id": "id"}, "enter_cell": {"cell": "cell"}, "map_entered": {"source_id": "id"}}
const CONDITIONS := {
	"scenario_node_is": {"scenario_node_id": "id"}, "flag_is": {"flag_id": "id", "value": "any"},
	"event_completed": {"event_id": "id"}, "reward_unclaimed": {"reward_id": "id"},
}
const STEPS := {
	"dialogue": {"dialogue_id": "id", "allow_cancel?": "bool"},
	"show_cg": {"asset_id": "id", "allow_cancel?": "bool"},
	"play_effect": {"cue_id": "id", "target_placement_id?": "id"},
	"battle": {"encounter_id": "id", "fixed_placement_id": "id"},
	"set_node": {"scenario_node_id": "id"}, "set_flag": {"flag_id": "id", "value": "any"},
	"set_map_state": {"map_id": "id", "target_id": "id", "variant_id": "id"},
	"join": {"party_preset_id": "id"}, "grant_reward": {"reward_id": "id"},
	"travel": {"map_id": "id", "spawn_id": "id"}, "set_checkpoint": {"checkpoint_id": "id"},
}

var problem: Variant
var _tables: Dictionary
var _catalogs: Dictionary
var _paths: Dictionary
var _locale: String
var _map_indices := {}
var _fixed_encounters := {}
var _random_encounters := {}
var _display_keys := {}
var _fixed_events := {}
var _reward_events := {}
var _equipment_instances := {}
var _triggers := {}


static func error(code: String, path: String, message: String) -> Dictionary:
	return {"code": code, "path": path, "message": message}


static func freeze(value: Variant) -> void:
	if value is Dictionary:
		for child in value.values():
			freeze(child)
		value.make_read_only()
	elif value is Array:
		for child in value:
			freeze(child)
		value.make_read_only()


static func integer(value: Variant, minimum: int = -MAX_INT, maximum: int = MAX_INT) -> bool:
	return number(value) and value >= minimum and value <= maximum and value == int(value)


static func number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))


static func valid_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.unicode_at(0) < 97 or value.unicode_at(0) > 122:
		return false
	for i in range(1, value.length()):
		var c: int = value.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


static func valid_path(value: Variant) -> bool:
	if not value is String or not value.begins_with("res://") or "\\" in value or ":" in value.substr(6):
		return false
	for part in value.substr(6).split("/"):
		if part in ["", ".", ".."]:
			return false
	return true


## Exported res:// paths are case-sensitive, even when source paths live on a case-folding filesystem.
static func exact_path_case(path: String, resource := false) -> bool:
	if OS.get_name() not in ["Windows", "macOS"]:
		return true
	var directory := "res://"
	var parts := path.substr(6).split("/")
	for i in range(parts.size() - 1):
		if parts[i] not in DirAccess.get_directories_at(directory):
			return false
		directory += parts[i] + "/"
	var files := ResourceLoader.list_directory(directory) if resource else DirAccess.get_files_at(directory)
	return parts[-1] in files


func _fail(code: String, path: String, message: String) -> bool:
	if problem == null:
		problem = error(code, path, message)
	return false


func _record(value: Variant, schema: Dictionary, path: String, code := "invalid_record") -> bool:
	if not value is Dictionary:
		return _fail(code, path, "Expected an object.")
	for key in value:
		if not schema.has(key) and not schema.has(str(key) + "?"):
			return _fail(code, path + "." + str(key), "Unknown field.")
	for field: String in schema:
		var key := field.trim_suffix("?")
		var child_path := path + "." + key
		if not value.has(key):
			if not field.ends_with("?"):
				return _fail(code, child_path, "Missing required field.")
		elif not _matches(value[key], schema[field], child_path):
			return _fail(code, child_path, "Expected %s." % str(schema[field]))
	return true


func _matches(value: Variant, rule: Variant, path: String) -> bool:
	if rule is Array:
		return value is String and value in rule
	match rule:
		"id": return valid_id(value)
		"string": return value is String
		"text", "key": return value is String and not value.strip_edges().is_empty()
		"path": return valid_path(value)
		"object": return value is Dictionary
		"array": return value is Array
		"nonempty_array": return value is Array and not value.is_empty()
		"int": return integer(value)
		"positive": return integer(value, 1)
		"natural": return integer(value, 0)
		"bool": return value is bool
		"number": return number(value)
		"slot": return value == null or integer(value, 0, 3)
		"cell": return _tuple(value, [0, 0])
		"pair": return _tuple(value, [-MAX_INT, -MAX_INT])
		"positive_pair": return _tuple(value, [1, 1])
		"rectangle": return _tuple(value, [0, 0, 1, 1])
		"any": return true
	if not value is Array or not NESTED.has(rule):
		return false
	var ids := {}
	for i in range(value.size()):
		var child := "%s[%d]" % [path, i]
		if not _record(value[i], NESTED[rule], child):
			return false
		if value[i].has("id") and not _unique(ids, value[i]["id"], child + ".id"):
			return false
	return true


func _tuple(value: Variant, minima: Array) -> bool:
	if not value is Array or value.size() != minima.size():
		return false
	for i in range(minima.size()):
		if not integer(value[i], minima[i]):
			return false
	return true


func _unique(seen: Dictionary, id: Variant, path: String) -> bool:
	if seen.has(id):
		return _fail("duplicate_id", path, "Duplicate ID or key %s." % str(id))
	seen[id] = true
	return true


func _known(index: Dictionary, id: Variant, path: String, kind := "definition") -> bool:
	return index.has(id) or _fail("invalid_reference", path, "Unknown %s: %s." % [kind, str(id)])


func manifest(value: Variant, path: String) -> bool:
	if not _record(value, MANIFEST, path, "invalid_manifest"):
		return false
	if value["schema_version"] != SCHEMA_VERSION:
		return _fail("unsupported_schema_version", path + ".schema_version", "Expected schema version 1.")
	if value["build_id"] != BUILD_ID:
		return _fail("wrong_build", path + ".build_id", "Expected build ID vsl.")
	var table_paths := {}
	for kind in SCHEMAS:
		table_paths[kind] = "path"
	return (_record(value["tables"], table_paths, path + ".tables", "invalid_manifest")
		and _record(value["catalogs"], CATALOG_PATHS, path + ".catalogs", "invalid_manifest"))


func index_table(kind: String, value: Variant, path: String) -> Dictionary:
	if not _record(value, {"schema_version": "int", "records": "array"}, path, "invalid_table"):
		return {}
	if value["schema_version"] != SCHEMA_VERSION:
		_fail("unsupported_schema_version", path + ".schema_version", "Expected schema version 1.")
		return {}
	var indexed := {}
	var schema: Dictionary = SCHEMAS[kind].merged({"id": "id"})
	for i in range(value["records"].size()):
		var row: Variant = value["records"][i]
		var field := "%s:records[%d]" % [path, i]
		if row is Dictionary and valid_id(row.get("id")):
			field += "(%s)" % row["id"]
		if not _record(row, schema, field):
			return {}
		var id: String = row["id"]
		if indexed.has(id):
			_fail("duplicate_id", field + ".id", "Duplicate %s ID %s." % [kind, id])
			return {}
		indexed[id] = row
	return indexed


func references(bundle: Dictionary, paths: Dictionary, catalog_paths: Dictionary, manifest_path: String) -> bool:
	_tables = bundle["tables"]
	_catalogs = bundle["catalogs"]
	_paths = paths
	_locale = bundle["locale"]
	if not _catalog_references(catalog_paths):
		return false
	for kind in _tables:
		for id in _tables[kind]:
			var path := "%s:%s.%s" % [paths[kind], kind, id]
			if not _references_for(kind, _tables[kind][id], path):
				return false
	for fixed_id in _fixed_encounters:
		if not _known(_fixed_events, fixed_id, "%s:fixed.%s" % [paths["encounters"], fixed_id], "owning event"):
			return false
	if not _acyclic(_triggers, paths["events"], "Unconditional map entry loop."):
		return false
	var entry: String = bundle["entry_checkpoint_id"]
	var preset: String = bundle["initial_party_preset_id"]
	var node: String = bundle["initial_scenario_node_id"]
	if (not _known(_tables["checkpoints"], entry, manifest_path + ".entry_checkpoint_id")
			or not _typed_ref(_tables["party_presets"], preset, "initial", manifest_path + ".initial_party_preset_id")
			or not _known(_tables["scenario_nodes"], node, manifest_path + ".initial_scenario_node_id")):
		return false
	var initial := {"scenario_node_id": node, "flags": default_flags(bundle),
		"completed_event_ids": {}, "claimed_reward_ids": {}}
	return (conditions_met(_tables["checkpoints"][entry]["conditions"], initial)
		or _fail("invalid_reference", manifest_path + ".entry_checkpoint_id", "Initial checkpoint conditions are false."))


func _catalog_references(paths: Dictionary) -> bool:
	var growth: Dictionary = _catalogs["growth"]
	var lynx: Dictionary = _catalogs["lynx_rules"]
	for field in ["link_gauge_max", "sync_max"]:
		if growth[field] != lynx[field]:
			return _fail("invalid_reference", paths["growth"] + ":" + field, "Must match the Lynx rules.")
	for id in growth["jobs"]:
		var job: Dictionary = growth["jobs"][id]
		var rule_sections := {"link_art_candidate_ids": "link_arts", "support_ids": "supports"}
		for field in rule_sections:
			for ref in job[field]:
				if not _known(lynx[rule_sections[field]],
						ref, "%s:jobs.%s.%s" % [paths["growth"], id, field]):
					return false
	for id in _catalogs["equipment"]["map_drops"]:
		if not _known(_tables["maps"], id, paths["equipment"] + ":map_drops." + id):
			return false

	# Build the local ID and reverse indexes before validating forward references.
	for id in _tables["maps"]:
		var row: Dictionary = _tables["maps"][id]
		var targets := _local_index(row["state_targets"])
		var variants := {}
		for target in targets:
			variants[target] = _local_index(targets[target]["variants"])
		_map_indices[id] = {"spawns": _local_index(row["spawns"]), "placements": _local_index(row["placements"]),
			"targets": targets, "variants": variants}
	for id in _tables["encounters"]:
		var row: Dictionary = _tables["encounters"][id]
		if row["kind"] == "fixed":
			var field := "%s:encounters.%s.fixed_placement_id" % [_paths["encounters"], id]
			if not row.has("fixed_placement_id"):
				return _fail("invalid_record", field, "Fixed encounters require a placement ID.")
			if not _unique(_fixed_encounters, row["fixed_placement_id"], field):
				return false
			_fixed_encounters[row["fixed_placement_id"]] = id
		else:
			_random_encounters[id] = row
	return true


func _references_for(kind: String, row: Dictionary, path: String) -> bool:
	match kind:
		"maps": return _map(row, path)
		"assets": return _asset(row, path)
		"cues": return _cue(row, path)
		"events": return _event(row, path)
		"dialogues": return _dialogue(row, path)
		"checkpoints":
			return (_spawn_ref(row["map_id"], row["spawn_id"], path)
				and _conditions(row["conditions"], path + ".conditions"))
		"flag_defs": return _flag(row, path)
		"party_presets": return _preset(row, path)
		"rewards":
			return (_counts(row["item_counts"], 1, path + ".item_counts")
				and _equipment(row["equipment"], path + ".equipment")
				and (not (row["item_counts"].is_empty() and row["equipment"].is_empty())
					or _fail("invalid_record", path, "Reward must grant an item or equipment.")))
		"encounters": return _encounter(row, path)
		"encounter_tables":
			if row["interval_cells"] <= 0 or row["chance"] < 0 or row["chance"] > 1 or row["entry_grace_cells"] < 0:
				return _fail("invalid_record", path, "Encounter interval, chance or grace is out of range.")
			var seen := {}
			for id in row["encounter_ids"]:
				if (not valid_id(id) or not _known(_random_encounters, id, path + ".encounter_ids")
						or not _unique(seen, id, path + ".encounter_ids")):
					return _fail("invalid_record", path + ".encounter_ids", "Expected unique random encounter IDs.")
			return true
		"characters":
			if row["battle_character_id"] != row["growth_character_id"]:
				return _fail("invalid_reference", path, "Battle and growth character keys must match.")
			return (_catalog_ref(row, "battle_character_id", _catalogs["battle"]["characters"], path)
				and _known(_catalogs["growth"]["characters"], row["growth_character_id"], path + ".growth_character_id")
				and _asset_refs(row, {"sprite_asset_id": "actor_sprite", "portrait_asset_id": "portrait",
					"battle_sprite_asset_id": "battle_sprite"}, path))
		"npcs":
			return (_optional_ref(row, "character_id", "characters", path)
				and _asset_refs(row, {"sprite_asset_id": "actor_sprite"}, path))
		"lynxes":
			return (_catalog_ref(row, "species_id", _catalogs["growth"]["species"], path)
				and _asset_refs(row, {"sprite_asset_id": "actor_sprite", "battle_sprite_asset_id": "battle_sprite"}, path))
		"enemies":
			return (_catalog_ref(row, "battle_enemy_id", _catalogs["battle"]["enemies"], path)
				and _known(_catalogs["lynx_rules"]["enemies"], row["battle_enemy_id"], path + ".battle_enemy_id", "Lynx enemy rules")
				and _optional_ref(row, "fx_cue_id", "cues", path)
				and _asset_refs(row, {"battle_sprite_asset_id": "battle_sprite"}, path))
		"equipment":
			return (_catalog_ref(row, "catalog_equipment_id", _catalogs["equipment"]["definitions"], path)
				and _asset_refs(row, {"icon_asset_id": "equipment_icon"}, path))
		"arts":
			var catalog: Dictionary = _catalogs["battle"]["arts"] if row["kind"] == "normal" else _catalogs["lynx_rules"]["link_arts"]
			return (_catalog_ref(row, "catalog_art_id", catalog, path, row["kind"])
				and _optional_ref(row, "fx_cue_id", "cues", path)
				and _asset_refs(row, {"se_asset_id": "se"}, path))
	return true


func _catalog_ref(row: Dictionary, field: String, index: Dictionary, path: String, group := "") -> bool:
	var id: String = row[field]
	if not _known(index, id, path + "." + field):
		return false
	var category := field + ":" + group
	if not _display_keys.has(category):
		_display_keys[category] = {}
	return _unique(_display_keys[category], id, path + "." + field)


static func _local_index(rows: Array) -> Dictionary:
	var result := {}
	for row: Dictionary in rows:
		result[row["id"]] = row
	return result


func _optional_ref(row: Dictionary, field: String, kind: String, path: String) -> bool:
	return not row.has(field) or _known(_tables[kind], row[field], path + "." + field, kind)


func _typed_ref(index: Dictionary, id: Variant, kind: String, path: String) -> bool:
	return (_known(index, id, path, kind)
		and (index[id]["kind"] == kind or _fail("invalid_reference", path, "Expected kind %s for %s." % [kind, id])))


func _asset_refs(row: Dictionary, fields: Dictionary, path: String) -> bool:
	for key in fields:
		if row.has(key) and not _typed_ref(_tables["assets"], row[key], fields[key], path + "." + key):
			return false
	return true


func _spawn_ref(map_id: String, spawn_id: String, path: String) -> bool:
	return (_known(_tables["maps"], map_id, path + ".map_id")
		and _known(_map_indices[map_id]["spawns"], spawn_id, path + ".spawn_id", "spawn"))


func _inside(cell: Array, row: Dictionary, path: String) -> bool:
	return ((cell[0] < row["width_cells"] and cell[1] < row["height_cells"])
		or _fail("invalid_reference", path, "Cell is outside the map."))


func _grid(grid: Array, row: Dictionary, path: String, frames: Variant = null) -> bool:
	if grid.size() != row["height_cells"]:
		return _fail("invalid_record", path, "Unexpected grid height.")
	for y in range(grid.size()):
		if not grid[y] is Array or grid[y].size() != row["width_cells"]:
			return _fail("invalid_record", "%s[%d]" % [path, y], "Unexpected grid width.")
		for x in range(grid[y].size()):
			var value: Variant = grid[y][x]
			var cell := "%s[%d][%d]" % [path, y, x]
			if frames == null:
				if not value is bool:
					return _fail("invalid_record", cell, "Expected a collision boolean.")
			elif value != null and (not valid_id(value) or not _known(frames, value, cell, "tile frame")):
				return _fail("invalid_reference", cell, "Expected an existing frame ID or null.")
	return true


func _map(row: Dictionary, path: String) -> bool:
	if (not _grid(row["collision"], row, path + ".collision")
			or not _optional_ref(row, "encounter_table_id", "encounter_tables", path)
			or not _asset_refs(row, {"bgm_asset_id": "bgm"}, path)):
		return false
	if row.has("encounter_cells"):
		if not row.has("encounter_table_id"):
			return _fail("invalid_record", path + ".encounter_cells", "Encounter cells require an encounter table.")
		var seen := {}
		for cell: Variant in row["encounter_cells"]:
			var field := path + ".encounter_cells"
			if not _matches(cell, "cell", field):
				return _fail("invalid_record", field, "Expected a map cell.")
			if (not _inside(cell, row, field)
					or not _unique(seen, Vector2i(int(cell[0]), int(cell[1])), field)):
				return false
	for layer: Dictionary in row["terrain_layers"]:
		var field := path + ".terrain_layers." + str(layer["id"])
		if not _asset_refs(layer, {"tileset_asset_id": "tileset"}, field):
			return false
		var asset: Dictionary = _tables["assets"][layer["tileset_asset_id"]]
		if not _grid(layer["tiles"], row, field + ".tiles", _local_index(asset.get("frames", []))):
			return false
	for spawn: Dictionary in row["spawns"]:
		if not _inside(spawn["cell"], row, path + ".spawns." + str(spawn["id"]) + ".cell"):
			return false
	for placement: Dictionary in row["placements"]:
		var field := path + ".placements." + str(placement["id"])
		if not _inside(placement["cell"], row, field + ".cell"):
			return false
		if (placement["kind"] == "npc") != placement.has("npc_id") or (placement["kind"] != "object" and placement.has("asset_id")):
			return _fail("invalid_record", field, "Placement fields do not match its kind.")
		if not _optional_ref(placement, "npc_id", "npcs", field) or not _asset_refs(placement, {"asset_id": "map_object"}, field):
			return false
	var writes := {"placement": {}, "collision": {}}
	for target: Dictionary in row["state_targets"]:
		if not _map_target(row, target, writes, path + ".state_targets." + str(target["id"])):
			return false
	for spawn: Dictionary in row["spawns"]:
		if not _safe_spawn(row, spawn["cell"], path + ".spawns." + str(spawn["id"]) + ".cell"):
			return false
	return true


func _map_target(row: Dictionary, target: Dictionary, writes: Dictionary, path: String) -> bool:
	var indices: Dictionary = _map_indices[row["id"]]
	if not _known(indices["variants"][target["id"]], target["default_variant_id"], path + ".default_variant_id"):
		return false
	for variant: Dictionary in target["variants"]:
		var field := path + ".variants." + str(variant["id"])
		var seen := {"placement": {}, "collision": {}}
		for override: Dictionary in variant["placement_overrides"]:
			var id: String = override["placement_id"]
			var placements: Dictionary = indices["placements"]
			if (not _known(placements, id, field + ".placement_overrides", "placement")
					or not _target_write(writes["placement"], seen["placement"], id, target["id"], field)):
				return false
			if override.has("cell") and not _inside(override["cell"], row, field + ".placement_overrides.cell"):
				return false
			if override.has("asset_id"):
				var kind: String = placements[id]["kind"]
				if kind == "activation":
					return _fail("invalid_record", field, "An activation placement cannot have an asset.")
				if not _asset_refs(override, {"asset_id": "actor_sprite" if kind == "npc" else "map_object"}, field):
					return false
		for override: Dictionary in variant["collision_overrides"]:
			if (not _inside(override["cell"], row, field + ".collision_overrides.cell")
					or not _target_write(writes["collision"], seen["collision"], cell_key(override["cell"]), target["id"], field)):
				return false
	return true


func _target_write(owners: Dictionary, seen: Dictionary, key: Variant, target: String, path: String) -> bool:
	if not _unique(seen, key, path):
		return false
	if owners.has(key) and owners[key] != target:
		return _fail("invalid_reference", path, "Multiple targets modify %s." % str(key))
	owners[key] = target
	return true


static func cell_key(cell: Array) -> Vector2i:
	return Vector2i(int(cell[0]), int(cell[1]))


static func blocked(map: Dictionary, cell: Vector2i, deltas: Dictionary) -> bool:
	var result: bool = map["collision"][cell.y][cell.x]
	for target: Dictionary in map["state_targets"]:
		var selected: String = deltas.get(target["id"], target["default_variant_id"])
		for variant: Dictionary in target["variants"]:
			if variant["id"] == selected:
				for change: Dictionary in variant["collision_overrides"]:
					if cell_key(change["cell"]) == cell:
						return change["blocked"]
	return result


func _safe_spawn(map: Dictionary, coords: Array, path: String) -> bool:
	var cell := cell_key(coords)
	if blocked(map, cell, {}):
		return _fail("invalid_reference", path, "Spawn is blocked in the default projection.")
	for target: Dictionary in map["state_targets"]:
		for variant: Dictionary in target["variants"]:
			if blocked(map, cell, {target["id"]: variant["id"]}):
				return _fail("invalid_reference", path, "Spawn is blocked by variant %s." % variant["id"])
	return true


func _asset(row: Dictionary, path: String) -> bool:
	var kind: String = row["kind"]
	if row.has("portrait_character_id"):
		var field := path + ".portrait_character_id"
		if kind != "portrait":
			return _fail("invalid_record", field, "Only portraits can declare a character.")
		if not _known(_tables["characters"], row["portrait_character_id"], field, "character"):
			return false
	var image := kind in IMAGE_KINDS
	var resource_type := "Texture2D" if image else ("Font" if kind == "font" else "AudioStream")
	if not exact_path_case(row["res_path"], true) or not ResourceLoader.exists(row["res_path"], resource_type):
		return _fail("invalid_resource", path + ".res_path", "Expected an available %s resource." % resource_type)
	var resource := ResourceLoader.load(row["res_path"], resource_type)
	if resource == null or not resource.is_class(resource_type):
		return _fail("invalid_resource", path + ".res_path", "Could not load %s." % resource_type)
	if image:
		if (not row.has("size_px") or row["size_px"][0] != resource.get_width()
				or row["size_px"][1] != resource.get_height()):
			return _fail("invalid_resource", path + ".size_px", "Declared texture dimensions must match the resource.")
		if not _frames_and_clips(row, path):
			return false
	elif row.has("size_px") or row.has("frames") or row.has("clips"):
		return _fail("invalid_record", path, "Only images can define pixel dimensions, frames and clips.")
	if (kind == "bgm") != row.has("loop"):
		return _fail("invalid_record", path + ".loop", "BGM requires a loop flag.")
	if (kind == "map_object") != row.has("default_frame_id"):
		return _fail("invalid_record", path + ".default_frame_id", "Map objects require a default frame.")
	if row.has("caption") and kind not in ["portrait", "cg"]:
		return _fail("invalid_record", path + ".caption", "Caption is only valid for portraits and CG.")
	if row.has("fallback_font_id"):
		if kind != "font":
			return _fail("invalid_record", path + ".fallback_font_id", "Only fonts can have a fallback font.")
		var seen := {}
		var next: Variant = row["id"]
		while next != null:
			if (not _unique(seen, next, path + ".fallback_font_id")
					or not _typed_ref(_tables["assets"], next, "font", path + ".fallback_font_id")):
				return false
			next = _tables["assets"][next].get("fallback_font_id")
	return true


func _frames_and_clips(row: Dictionary, path: String) -> bool:
	var kind: String = row["kind"]
	var frames := _local_index(row.get("frames", []))
	var clips := _local_index(row.get("clips", []))
	if kind in ["actor_sprite", "tileset", "map_object"] and frames.is_empty():
		return _fail("invalid_record", path + ".frames", "This asset kind requires frames.")
	if kind == "map_object" and not _known(frames, row.get("default_frame_id"), path + ".default_frame_id", "frame"):
		return false
	for id in frames:
		var frame: Dictionary = frames[id]
		var rect: Array = frame["rect_px"]
		var field := path + ".frames." + str(id)
		if rect[0] + rect[2] > row["size_px"][0] or rect[1] + rect[3] > row["size_px"][1]:
			return _fail("invalid_record", field + ".rect_px", "Frame is outside the texture.")
		if kind in ["actor_sprite", "map_object"] and not frame.has("anchor_px"):
			return _fail("invalid_record", field + ".anchor_px", "A foot anchor is required.")
		if frame.has("anchor_px"):
			var anchor: Array = frame["anchor_px"]
			if anchor[0] < 0 or anchor[0] > rect[2] or anchor[1] < 0 or anchor[1] > rect[3]:
				return _fail("invalid_record", field + ".anchor_px", "Anchor is outside the frame bounds.")
	for id in clips:
		for i in range(clips[id]["frames"].size()):
			var step: Variant = clips[id]["frames"][i]
			var field := "%s.clips.%s.frames[%d]" % [path, id, i]
			if (not _record(step, {"frame_id": "id", "duration_ms": "positive"}, field)
					or not _known(frames, step["frame_id"], field + ".frame_id", "frame")):
				return false
	if kind == "actor_sprite":
		for direction in DIRECTIONS:
			var idle := "idle_" + str(direction)
			var walk := "walk_" + str(direction)
			if not _known(clips, idle, path + ".clips") or not _known(clips, walk, path + ".clips"):
				return false
			if not clips[walk]["loop"]:
				return _fail("invalid_record", path + ".clips." + walk + ".loop", "Walk must loop.")
	return true


func _cue(row: Dictionary, path: String) -> bool:
	if (row["kind"] != "audio") != row.has("visual_asset_id") or (row["kind"] != "visual") != row.has("se_asset_id"):
		return _fail("invalid_record", path, "Cue assets do not match the cue kind.")
	if not _asset_refs(row, {"visual_asset_id": "effect_texture", "se_asset_id": "se"}, path):
		return false
	if row.has("clip_id"):
		if not row.has("visual_asset_id"):
			return _fail("invalid_record", path + ".clip_id", "A clip requires a visual asset.")
		var asset: Dictionary = _tables["assets"][row["visual_asset_id"]]
		return _known(_local_index(asset.get("clips", [])), row["clip_id"], path + ".clip_id", "clip")
	return true


static func dialogue_portrait_override_error(page: Dictionary, assets: Dictionary, path: String) -> Variant:
	if not page.has("portrait_asset_id"):
		return null
	if page["speaker_kind"] != "companion":
		return error("invalid_record", path, "Only companion pages can specify a portrait.")
	var id: Variant = page["portrait_asset_id"]
	if not valid_id(id):
		return error("invalid_record", path, "Expected a portrait asset ID.")
	var asset: Variant = assets.get(id)
	if asset == null:
		return error("invalid_reference", path, "Unknown portrait: %s." % id)
	if asset["kind"] != "portrait":
		return error("invalid_reference", path, "Expected kind portrait for %s." % id)
	if asset.get("portrait_character_id") != page["speaker_id"]:
		return error("invalid_reference", path, "Portrait %s must declare speaker %s as its character." % [
			id, page["speaker_id"]])
	return null


func _dialogue(row: Dictionary, path: String) -> bool:
	for i in range(row["pages"].size()):
		var page: Variant = row["pages"][i]
		var field := "%s.pages[%d]" % [path, i]
		if not _record(page, {"speaker_kind": ["npc", "companion", "narrator"], "text": "text",
				"speaker_id?": "id", "se_asset_id?": "id", "portrait_asset_id?": "id"}, field):
			return false
		var kind: String = page["speaker_kind"]
		if (kind != "narrator") != page.has("speaker_id"):
			return _fail("invalid_record", field + ".speaker_id", "Speaker ID does not match the speaker kind.")
		if kind == "npc" and not _known(_tables["npcs"], page["speaker_id"], field + ".speaker_id"):
			return false
		if kind == "companion":
			if not _known(_tables["characters"], page["speaker_id"], field + ".speaker_id"):
				return false
			if not _tables["characters"][page["speaker_id"]].has("portrait_asset_id"):
				return _fail("invalid_reference", field + ".speaker_id", "Companion needs a portrait.")
		var portrait_error: Variant = dialogue_portrait_override_error(page, _tables["assets"], field + ".portrait_asset_id")
		if portrait_error != null:
			return _fail(portrait_error["code"], portrait_error["path"], portrait_error["message"])
		if not _asset_refs(page, {"se_asset_id": "se"}, field):
			return false
	return true


func _encounter(row: Dictionary, path: String) -> bool:
	var battle: Dictionary = _catalogs["battle"]
	if Battle.find_formation(battle, row["kind"], row["id"]) != row["formation_id"]:
		return _fail("invalid_reference", path + ".formation_id", "Encounter ID and kind must match the formation.")
	if row["kind"] == "random" and row.has("fixed_placement_id"):
		return _fail("invalid_record", path + ".fixed_placement_id", "Random encounters have no fixed placement.")
	var enemies := {}
	for definition: Dictionary in _tables["enemies"].values():
		enemies[definition["battle_enemy_id"]] = true
	for slot: Dictionary in battle["formations"][row["formation_id"]]["enemy_slots"]:
		if not _known(enemies, slot["enemy_id"], path + ".formation_id", "EnemyDef for formation slot"):
			return false
		for preset: Dictionary in _tables["party_presets"].values():
			for member: Dictionary in preset["members"]:
				if member["unit_id"] == slot["unit_id"]:
					return _fail("invalid_reference", path + ".formation_id", "Enemy slot ID collides with a party member.")
	return (_optional_ref(row, "intro_cue_id", "cues", path)
		and _asset_refs(row, {"background_asset_id": "battle_background", "bgm_asset_id": "bgm"}, path))


func _flag(row: Dictionary, path: String) -> bool:
	var int_flag: bool = row["type"] == "int"
	if (int_flag != row.has("min") or int_flag != row.has("max")
			or (row["type"] == "enum") != row.has("values")):
		return _fail("invalid_record", path, "Flag fields do not match its type.")
	if row.has("values"):
		var seen := {}
		for value in row["values"]:
			if not value is String or not _unique(seen, value, path + ".values"):
				return _fail("invalid_record", path + ".values", "Expected unique enum strings.")
	return flag_value(row, row["default"]) or _fail("invalid_record", path + ".default", "Invalid flag value.")


static func flag_value(definition: Dictionary, value: Variant) -> bool:
	match definition["type"]:
		"bool": return value is bool
		"int":
			return (definition.has_all(["min", "max"])
				and integer(value, int(definition["min"]), int(definition["max"])))
		"enum": return value is String and value in definition.get("values", [])
	return false


static func default_flags(bundle: Dictionary) -> Dictionary:
	var flags := {}
	for id in bundle["tables"]["flag_defs"]:
		var definition: Dictionary = bundle["tables"]["flag_defs"][id]
		var value: Variant = definition["default"]
		flags[id] = int(value) if definition["type"] == "int" else value
	return flags


static func conditions_met(conditions: Array, state: Dictionary) -> bool:
	for condition: Dictionary in conditions:
		match condition["kind"]:
			"scenario_node_is":
				if state["scenario_node_id"] != condition["scenario_node_id"]:
					return false
			"flag_is":
				if state["flags"][condition["flag_id"]] != condition["value"]:
					return false
			"event_completed":
				if not state["completed_event_ids"].has(condition["event_id"]):
					return false
			"reward_unclaimed":
				if state["claimed_reward_ids"].has(condition["reward_id"]):
					return false
	return true


func _tagged(value: Variant, tags: Dictionary, path: String) -> bool:
	if not value is Dictionary or not value.get("kind") is String or not tags.has(value["kind"]):
		return _fail("invalid_record", path + ".kind", "Unknown or missing tag.")
	return _record(value, tags[value["kind"]].merged({"kind": "string"}), path)


func _flag_ref(row: Dictionary, path: String) -> bool:
	var id: String = row["flag_id"]
	return (_known(_tables["flag_defs"], id, path + ".flag_id")
		and (flag_value(_tables["flag_defs"][id], row["value"])
			or _fail("invalid_reference", path + ".value", "Value does not match flag %s." % id)))


func _conditions(conditions: Array, path: String) -> bool:
	for i in range(conditions.size()):
		var row: Variant = conditions[i]
		var field := "%s[%d]" % [path, i]
		if not _tagged(row, CONDITIONS, field):
			return false
		match row["kind"]:
			"scenario_node_is":
				if not _known(_tables["scenario_nodes"], row["scenario_node_id"], field + ".scenario_node_id"):
					return false
			"flag_is":
				if not _flag_ref(row, field):
					return false
			"event_completed":
				var id: String = row["event_id"]
				if not _known(_tables["events"], id, field + ".event_id"):
					return false
				if _tables["events"][id]["repeat"] != "once":
					return _fail("invalid_reference", field + ".event_id", "Completion conditions require a once event.")
			"reward_unclaimed":
				if not _known(_tables["rewards"], row["reward_id"], field + ".reward_id"):
					return false
	return true


func _event(row: Dictionary, path: String) -> bool:
	var map_id: String = row["map_id"]
	var trigger: Dictionary = row["trigger"]
	if (not _known(_tables["maps"], map_id, path + ".map_id")
			or not _tagged(trigger, TRIGGERS, path + ".trigger")
			or not _conditions(row["conditions"], path + ".conditions")):
		return false
	var index: Dictionary = _map_indices[map_id]
	match trigger["kind"]:
		"interact":
			if not _known(index["placements"], trigger["source_id"], path + ".trigger.source_id", "placement"):
				return false
		"map_entered":
			if not _known(index["spawns"], trigger["source_id"], path + ".trigger.source_id", "spawn"):
				return false
		"enter_cell":
			if not _inside(trigger["cell"], _tables["maps"][map_id], path + ".trigger.cell"):
				return false
	var seen := {}
	var mutated := false
	for i in range(row["steps"].size()):
		var step: Variant = row["steps"][i]
		var field := "%s.steps[%d]" % [path, i]
		if not _tagged(step, STEPS, field):
			return false
		var kind: String = step["kind"]
		if kind in ["battle", "travel", "set_checkpoint"] and not _unique(seen, kind, field + ".kind"):
			return false
		if row["repeat"] == "repeatable" and kind not in ["dialogue", "show_cg", "play_effect"]:
			return _fail("invalid_record", field, "Repeatable events can only present dialogue, CG and effects.")
		if not _event_step(row, step, field, i, mutated):
			return false
		mutated = mutated or kind not in ["dialogue", "show_cg", "play_effect", "battle"]
	return true


func _event_step(event: Dictionary, step: Dictionary, path: String, i: int, mutated: bool) -> bool:
	var steps: Array = event["steps"]
	match step["kind"]:
		"dialogue":
			var id: String = step["dialogue_id"]
			return (_known(_tables["dialogues"], id, path + ".dialogue_id")
				and (_tables["dialogues"][id]["locale"] == _locale
					or _fail("invalid_reference", path + ".dialogue_id", "Dialogue locale does not match the manifest.")))
		"show_cg": return _asset_refs(step, {"asset_id": "cg"}, path)
		"play_effect":
			return (_known(_tables["cues"], step["cue_id"], path + ".cue_id")
				and (not step.has("target_placement_id")
					or _known(_map_indices[event["map_id"]]["placements"], step["target_placement_id"],
						path + ".target_placement_id", "placement")))
		"battle":
			var id: String = step["encounter_id"]
			if not _typed_ref(_tables["encounters"], id, "fixed", path + ".encounter_id"):
				return false
			var placement: String = step["fixed_placement_id"]
			if _fixed_encounters.get(placement) != id:
				return _fail("invalid_reference", path + ".fixed_placement_id", "Fixed placement and encounter do not match.")
			var formation: String = _tables["encounters"][id]["formation_id"]
			if mutated and _catalogs["battle"]["formations"][formation]["escape_allowed"]:
				return _fail("invalid_record", path, "An escapable fixed battle cannot follow a state mutation.")
			return _unique(_fixed_events, placement, path + ".fixed_placement_id")
		"set_node": return _known(_tables["scenario_nodes"], step["scenario_node_id"], path + ".scenario_node_id")
		"set_flag": return _flag_ref(step, path)
		"set_map_state":
			var map_id: String = step["map_id"]
			var target_id: String = step["target_id"]
			return (_known(_tables["maps"], map_id, path + ".map_id")
				and _known(_map_indices[map_id]["targets"], target_id, path + ".target_id")
				and _known(_map_indices[map_id]["variants"][target_id], step["variant_id"], path + ".variant_id"))
		"join": return _typed_ref(_tables["party_presets"], step["party_preset_id"], "join", path + ".party_preset_id")
		"grant_reward":
			var id: String = step["reward_id"]
			return _known(_tables["rewards"], id, path + ".reward_id") and _unique(_reward_events, id, path + ".reward_id")
		"travel":
			if i != steps.size() - 1 and (i != steps.size() - 2 or not steps[-1] is Dictionary or steps[-1].get("kind") != "set_checkpoint"):
				return _fail("invalid_record", path, "Travel must be last or immediately before the final checkpoint.")
			var trigger: Dictionary = event["trigger"]
			if trigger["kind"] == "map_entered" and event["conditions"].is_empty():
				var origin := "%s/%s" % [event["map_id"], trigger["source_id"]]
				var arrival := "%s/%s" % [step["map_id"], step["spawn_id"]]
				if not _triggers.has(origin):
					_triggers[origin] = []
				_triggers[origin].append(arrival)
			return _spawn_ref(step["map_id"], step["spawn_id"], path)
		"set_checkpoint":
			if i != steps.size() - 1:
				return _fail("invalid_record", path, "Checkpoint must be the final step.")
			var id: String = step["checkpoint_id"]
			if not _known(_tables["checkpoints"], id, path + ".checkpoint_id"):
				return false
			if i > 0 and steps[i - 1]["kind"] == "travel":
				var checkpoint: Dictionary = _tables["checkpoints"][id]
				for key in ["map_id", "spawn_id"]:
					if checkpoint[key] != steps[i - 1][key]:
						return _fail("invalid_reference", path + ".checkpoint_id", "Checkpoint does not match the travel destination.")
			return true
	return false


func _acyclic(graph: Dictionary, path: String, message: String) -> bool:
	# Remove sinks and their incoming edges. A nonempty remainder contains a cycle.
	var out_degree := {}
	var incoming := {}
	for node in graph:
		out_degree[node] = graph[node].size()
		for neighbor in graph[node]:
			if not incoming.has(neighbor):
				incoming[neighbor] = []
			incoming[neighbor].append(node)
	var ready := []
	for node in incoming:
		if not graph.has(node):
			ready.append(node)
	while not ready.is_empty():
		for node in incoming.get(ready.pop_back(), []):
			out_degree[node] -= 1
			if out_degree[node] == 0:
				ready.append(node)
				out_degree.erase(node)
	return out_degree.is_empty() or _fail("invalid_reference", path + ":" + str(out_degree.keys()[0]), message)


func _counts(counts: Dictionary, minimum: int, path: String) -> bool:
	for id in counts:
		var field := path + "." + str(id)
		if not _known(_catalogs["battle"]["items"], id, field):
			return false
		if not integer(counts[id], minimum, EquipmentState.MAX_AMOUNT):
			return _fail("invalid_record", field, "Item count is out of range.")
	return true


func _equipment(rows: Array, path: String) -> bool:
	var instances := {}
	for row: Dictionary in rows:
		var id: String = row["instance_id"]
		var field := path + "." + id
		if (not _unique(_equipment_instances, id, field)
				or not _known(_tables["equipment"], row["equipment_id"], field + ".equipment_id")):
			return false
		instances[id] = _equipment_instance(row, _tables)
	var reader := EquipmentState.new("invalid_record")
	return (reader.normalize_instances(instances, _catalogs["equipment"])
		or _fail(reader.problem["code"], path + "." + reader.problem["path"], reader.problem["message"]))


static func _equipment_instance(row: Dictionary, tables: Dictionary) -> Dictionary:
	return {"definition_id": tables["equipment"][row["equipment_id"]]["catalog_equipment_id"],
		"affixes": row["affixes"].duplicate(true)}


func _preset(row: Dictionary, path: String) -> bool:
	if row.has("allow_slot_fallback") and row["kind"] != "join":
		return _fail("invalid_record", path + ".allow_slot_fallback", "Only joining presets can use slot fallback.")
	if (row["members"].is_empty() or not _counts(row["inventory"], 0, path + ".inventory")
			or not _equipment(row["equipment"], path + ".equipment")):
		return _fail("invalid_record", path, "A party preset requires at least one member.")
	var units := {}
	var characters := {}
	var links := {}
	var slots := {}
	var equipped := {}
	var instances := {}
	for item: Dictionary in row["equipment"]:
		instances[item["instance_id"]] = _equipment_instance(item, _tables)
	for member: Dictionary in row["members"]:
		var field := path + ".members." + str(member["unit_id"])
		if (not _unique(units, member["unit_id"], field + ".unit_id")
				or not _unique(characters, member["character_id"], field + ".character_id")
				or not _unique(links, member["lynx_instance_id"], field + ".lynx_instance_id")
				or not _known(_tables["characters"], member["character_id"], field + ".character_id")
				or not _known(_tables["lynxes"], member["lynx_id"], field + ".lynx_id")):
			return false
		if member["active_slot"] != null and not _unique(slots, int(member["active_slot"]), field + ".active_slot"):
			return false
		if not _record(member["equipment_slots"], {"weapon": "any", "armor": "any", "accessory": "any"}, field + ".equipment_slots"):
			return false
		var species: String = _tables["lynxes"][member["lynx_id"]]["species_id"]
		var job: String = _catalogs["growth"]["species"][species]["base_job_id"]
		for slot in member["equipment_slots"]:
			var equipment_id: Variant = member["equipment_slots"][slot]
			if equipment_id != null:
				var slot_key: String = "accessory_1" if slot == "accessory" else slot
				var reason: Variant = Loadout.equip_reason(slot_key, equipment_id, instances, _catalogs["equipment"], equipped, job)
				if reason != null:
					return _fail("invalid_reference", field + ".equipment_slots." + slot, str(reason))
				equipped[equipment_id] = true
	var sample := preset_validation_input(row, _tables)
	var checked := GrowthState.validate(sample, _catalogs["growth"], _catalogs["battle"])
	if checked["error"] != null:
		return _fail("invalid_reference", path + "." + checked["error"]["path"], checked["error"]["message"])
	if row["kind"] == "initial" and not has_living_member(checked["state"]):
		return _fail("invalid_record", path + ".members", "Initial preset requires a living active member.")
	return true


## A validation probe for one preset in isolation. The PartyService owns live initial/join operations.
## The fixture mock uses the same probe to furnish a state for the launch and host checks.
static func preset_validation_input(preset: Dictionary, tables: Dictionary) -> Dictionary:
	var state := {"version": 2, "revision": 0, "members": {}, "roster": [], "active_slots": [null, null, null, null],
		"owned_lynxes": {}, "links": {}, "sync": {}, "inventory": preset["inventory"].duplicate(true),
		"materials": {}, "equipment_instances": {}}
	for item: Dictionary in preset["equipment"]:
		state["equipment_instances"][item["instance_id"]] = _equipment_instance(item, tables)
	for member: Dictionary in preset["members"]:
		var unit: String = member["unit_id"]
		var instance: String = member["lynx_instance_id"]
		var slots: Dictionary = member["equipment_slots"]
		state["members"][unit] = {
			"character_id": tables["characters"][member["character_id"]]["growth_character_id"],
			"exp": member["exp"], "hp": member["hp"], "ap": member["ap"], "link_gauge": 0,
			"equipment_ids": [], "inherited_art_ids": [], "protocol_wins": {}, "learned_art_ids": [],
			"equipment_slots": {"weapon": slots["weapon"], "armor": slots["armor"],
				"accessory_1": slots["accessory"], "accessory_2": null},
		}
		state["roster"].append(unit)
		state["owned_lynxes"][instance] = {"species_id": tables["lynxes"][member["lynx_id"]]["species_id"],
			"learning": 0, "evolution_id": null}
		state["links"][unit] = instance
		state["sync"][unit] = {instance: 0}
		if member["active_slot"] != null:
			state["active_slots"][int(member["active_slot"])] = unit
	return state


static func has_living_member(growth: Dictionary) -> bool:
	for unit in growth["active_slots"]:
		if unit != null and growth["members"][unit]["hp"] > 0:
			return true
	return false
