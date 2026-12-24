extends RefCounted

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Launch := preload("res://src/game/vsl/launch.gd")
const OUTPUT := "res://build/vsl-battle/"
const EXTRA_MEMBERS := ["sora", "ren", "mio"]


static func load_bundle(preset_id := "initial", defeat := false) -> Dictionary:
	var output := OUTPUT.path_join(str(OS.get_process_id()))
	DirAccess.make_dir_recursive_absolute(output)
	var manifest := _read(Launch.FIXTURE_MANIFEST)
	var tables: Dictionary = manifest["tables"]
	var catalogs: Dictionary = manifest["catalogs"]
	var characters := _read(tables["characters"])
	var battle := _read(catalogs["battle"])
	var growth := _read(catalogs["growth"])
	var rules := _read(catalogs["lynx_rules"])
	var equipment := _read(catalogs["equipment"])
	var presets := _read(tables["party_presets"])
	for id: String in EXTRA_MEMBERS:
		characters["records"].append(characters["records"][1].merged({
			"id": id, "battle_character_id": id, "growth_character_id": id,
		}, true))
		battle["characters"][id] = battle["characters"]["ito"].duplicate(true)
		growth["characters"][id] = growth["characters"]["ito"].duplicate(true)

	var first: Dictionary = presets["records"][0]
	first["equipment"].append({"instance_id": "trail_start", "equipment_id": "trail_coat", "affixes": []})
	first["members"][0]["equipment_slots"]["armor"] = "trail_start"
	var join: Dictionary = presets["records"][1]
	join["equipment"].append({"instance_id": "trail_join", "equipment_id": "trail_coat", "affixes": []})
	join["inventory"]["salve"] = 2
	join["members"][0]["equipment_slots"]["armor"] = "trail_join"
	var ito: Dictionary = join["members"][0]
	var duo := {"id": "duo", "kind": "initial", "members": [
		first["members"][0].merged({"equipment_slots": ito["equipment_slots"].merged({"armor": null}, true)}, true),
		ito.merged({"equipment_slots": ito["equipment_slots"].merged({"armor": null}, true)}, true),
	], "inventory": {"salve": 2}, "equipment": []}
	var five := duo.duplicate(true)
	five["id"] = "five"
	for index in range(EXTRA_MEMBERS.size()):
		var id: String = EXTRA_MEMBERS[index]
		five["members"].append(_member(ito, id, index + 2 if index < 2 else null, 0 if index == 0 else 20))
	var reserve := {"id": "join_mio", "kind": "join", "members": [_member(ito, "mio", null, 12)],
		"inventory": {}, "equipment": []}
	presets["records"].append_array([duo, five, reserve])

	battle["arts"]["flash"] = battle["characters"]["nagi"]["attack"].duplicate(true)
	var flash: Dictionary = battle["arts"]["flash"]
	flash["name"] = "ひらめき"
	flash["ap_cost"] = 2
	flash["effect"]["hit_rate"] = 1.0
	growth["jobs"]["scout"]["native_art_ids"] = ["flash"]
	growth["jobs"]["scout"]["native_art_min_stage"] = {"flash": 0}
	growth["protocols"]["flash"] = {"source_species_ids": ["spark"], "required_capabilities": [],
		"victories_required": 1, "capacity_cost": 1}
	var arts := _read(tables["arts"])
	arts["records"].append({"id": "flash", "kind": "normal", "catalog_art_id": "flash"})

	for enemy: Dictionary in battle["enemies"].values():
		enemy["stats"]["max_hp"] = 5
		enemy["stats"]["physical_defense"] = 0
		enemy["stats"]["physical_attack"] = 2
		enemy["stats"]["speed"] = 8
		enemy["strength"] = 2
		enemy["attack"]["effect"]["hit_rate"] = 1.0
	battle["formations"]["glade_wisp"]["enemy_slots"].append_array([
		{"unit_id": "enemy_second", "enemy_id": "wisp"},
		{"unit_id": "enemy_third", "enemy_id": "sentinel"},
	])
	rules["gauge_gain"]["base_by_kind"]["art"] = 5
	equipment["map_drops"]["glade"]["trail_coat"] = 100
	equipment["enemy_drops"] = {"wisp": {"trail_coat": 100}, "sentinel": {"trail_coat": 100}}
	equipment["affixes"]["guard"] = {"label": "守り", "stat": "physical_defense", "min": 1, "max": 100}
	equipment["definitions"]["trail_coat"]["affix_ids"] = ["guard"]
	if defeat:
		var stats: Dictionary = battle["enemies"]["wisp"]["stats"]
		stats["speed"] = 90
		stats["physical_attack"] = 200
		stats["max_hp"] = 200

	tables["characters"] = _write(output, "characters", characters)
	tables["party_presets"] = _write(output, "party_presets", presets)
	tables["arts"] = _write(output, "arts", arts)
	catalogs["battle"] = _write(output, "battle", battle)
	catalogs["growth"] = _write(output, "growth", growth)
	catalogs["lynx_rules"] = _write(output, "rules", rules)
	catalogs["equipment"] = _write(output, "equipment", equipment)
	manifest["initial_party_preset_id"] = preset_id
	return Loader.load(_write(output, "manifest", manifest))


static func _member(base: Dictionary, id: String, slot: Variant, hp: int) -> Dictionary:
	return base.merged({"unit_id": id, "character_id": id, "lynx_instance_id": id + "_spark",
		"active_slot": slot, "hp": hp, "equipment_slots": {"weapon": null, "armor": null, "accessory": null}}, true)


static func _read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


static func _write(output: String, id: String, value: Dictionary) -> String:
	var path := output.path_join(id + ".json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value))
	file.close()
	return path
