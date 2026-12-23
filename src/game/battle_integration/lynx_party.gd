extends RefCounted

const GrowthCatalog := preload("res://src/data/lynx/growth_catalog.gd")
const EquipmentCatalog := preload("res://src/data/equipment/equipment_catalog.gd")
const BattleRules := preload("res://src/data/battle/lynx_battle_data.gd")
const Party := preload("res://src/game/battle_integration/party.gd")


static func load_trial(party: Dictionary, catalog: Dictionary, domain: Script,
		with_equipment: bool = false, demo: bool = false) -> Dictionary:
	var growth := GrowthCatalog.load_catalog(catalog)
	if growth["error"] != null:
		return {"error": growth["error"]}
	var initial := GrowthCatalog.load_initial()
	if initial["error"] != null:
		return {"error": initial["error"]}
	var rules := BattleRules.load_rules(catalog)
	if rules["error"] != null:
		return {"error": rules["error"]}
	var definitions: Dictionary = growth["catalog"]
	for key in ["link_gauge_max", "sync_max"]:
		if definitions[key] != rules["rules"][key]:
			return {"error": BattleRules.error("invalid_catalog", "Growth and battle limits differ.", key)}
	var initialized: Dictionary = domain.initialize_from_v1(party, initial["initial"], definitions, catalog)
	if initialized["error"] == null and with_equipment:
		var equipment := EquipmentCatalog.load_catalog(definitions["jobs"], catalog["enemies"])
		if equipment["error"] != null:
			return {"error": equipment["error"]}
		definitions["equipment"] = equipment["catalog"]
		initialized = _initialize_equipment(initialized["state"], definitions, catalog, domain, demo)
	return {"state": initialized["state"], "growth": definitions, "rules": rules["rules"], "error": initialized["error"]}


static func _initialize_equipment(state: Dictionary, growth: Dictionary, catalog: Dictionary,
		domain: Script, demo: bool) -> Dictionary:
	var upgraded: Dictionary = domain.upgrade_to_v2(state, growth, catalog)
	if upgraded["error"] != null:
		return upgraded
	var equipped: Dictionary = upgraded["state"]
	equipped["equipment_instances"] = {
		"starter_reed_coat": {"definition_id": "reed_coat", "affixes": [{"id": "guard", "value": 1}] if demo else []},
		"starter_reed_blade": {"definition_id": "reed_blade", "affixes": []},
	}
	equipped["members"]["p_rowan"]["equipment_slots"]["armor"] = "starter_reed_coat"
	return domain.validate_state(equipped, growth, catalog)


static func prepare_start(state: Dictionary, growth: Dictionary, catalog: Dictionary,
		domain: Script, formation: String, battle_id: String) -> Dictionary:
	var profiles: Dictionary = domain.build_profiles(state, growth, catalog)
	if profiles["error"] != null:
		return {"error": profiles["error"]}
	var owned_ids: Array = state["owned_lynxes"].keys()
	owned_ids.sort()
	var pairs := {}
	var rows := []
	for unit_id: String in state["roster"]:
		var member: Dictionary = state["members"][unit_id]
		var instance_id: String = state["links"][unit_id]
		var species_id: String = state["owned_lynxes"][instance_id]["species_id"]
		pairs[unit_id] = instance_id
		rows.append({"unit_id": unit_id, "character_id": member["character_id"],
			"lynx_id": instance_id, "lynx_name": growth["species"][species_id]["name"],
			"hp": member["hp"], "ap": member["ap"]})
	var start := Party.battle_start({"version": 1, "party": rows, "active_slots": state["active_slots"],
		"inventory": state["inventory"], "strength_overrides": profiles["strength_overrides"]},
		formation, battle_id)
	if start["active_slots"].count(null) == start["active_slots"].size():
		return {"error": BattleRules.error("invalid_start", "No living party member can enter battle.", "party")}
	return {"start": start, "context": profiles["context"], "recipients": {
		"revision": state["revision"], "owned_ids": owned_ids, "linked_pairs": pairs,
		"native_art_ids_by_unit": profiles["native_art_ids_by_unit"],
	}, "error": null}
