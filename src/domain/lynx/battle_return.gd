extends "res://src/data/lynx/value_reader.gd"

const Profiles := preload("res://src/domain/lynx/growth_profiles.gd")
const Rules := preload("res://src/domain/lynx/growth_rules.gd")
const Loot := preload("res://src/domain/equipment/loot.gd")
const RESULT_FIELDS := ["battle_id", "attempt", "outcome", "party_vitals", "inventory", "rewards", "available_actions", "lynx"]
const LYNX_FIELDS := ["version", "link_gauge_by_unit", "learning_per_owned", "sync_per_pair", "experienced_unit_ids"]
const RECIPIENT_FIELDS := ["revision", "owned_ids", "linked_pairs", "native_art_ids_by_unit"]


static func prepare(state: Dictionary, growth: Dictionary, battle: Dictionary, start: Variant,
		context: Variant, recipients: Variant, result: Variant, loot_context: Variant,
		recover_on_victory: bool) -> Dictionary:
	var reader := new("result_apply_failed")
	var expected := Profiles.build(state, growth, battle)
	if (not reader._validate_snapshot(state, battle, start, context, recipients, expected)
			or not reader._validate_result(state, growth, start, expected["context"], result)):
		return {"state": null, "error": reader.problem}
	var updated := state.duplicate(true)
	reader._apply_vitals(updated, result)
	if result["outcome"] == "victory" and not reader._apply_rewards(updated, growth, recipients, result):
		return {"state": null, "error": reader.problem}
	var drops := {}
	if result["outcome"] == "victory" and loot_context != null:
		drops = reader._prepare_equipment(state, growth, battle, start, loot_context)
		if reader.problem != null:
			return {"state": null, "error": reader.problem}
		updated["equipment_instances"].merge(drops.duplicate(true))
	var replenish: bool = recover_on_victory and result["outcome"] == "victory"
	if not Rules.cap_vitals(updated, growth, battle, reader, replenish):
		return {"state": null, "error": reader.problem}
	if updated != state:
		if not reader.integer(state["revision"] + 1, "revision"):
			return {"state": null, "error": reader.problem}
		updated["revision"] += 1
	var prepared := {"state": updated, "error": null}
	if state["version"] == 2:
		prepared["equipment_drops"] = drops
	return prepared


func _prepare_equipment(state: Dictionary, growth: Dictionary, battle: Dictionary, start: Dictionary,
		loot_context: Variant) -> Dictionary:
	if state["version"] != 2:
		fail("loot_context", "Equipment rewards need a version 2 growth state.")
		return {}
	if (not fields(loot_context, ["map_id", "loot_seed"], "loot_context")
			or not id(loot_context["map_id"], "loot_context.map_id")
			or not integer(loot_context["loot_seed"], "loot_context.loot_seed", 0, Loot.MAX_SEED)):
		return {}
	var slots: Array = battle["formations"][start["formation_id"]]["enemy_slots"]
	var enemy_ids := slots.map(func(slot: Dictionary) -> String: return slot["enemy_id"])
	var drops := Loot.generate(growth["equipment"], start["battle_id"], loot_context["map_id"],
		enemy_ids, int(loot_context["loot_seed"]))
	for instance_id in drops:
		if state["equipment_instances"].has(instance_id):
			fail("equipment_instances." + instance_id, "This encounter's equipment is already owned.")
			return {}
	return drops


func _validate_snapshot(state: Dictionary, battle: Dictionary, start: Variant,
		context: Variant, recipients: Variant, expected: Dictionary) -> bool:
	if (not fields(start, [], "start") or not fields(context, ["version", "party_by_unit"], "context")
			or not version(context["version"], "context.version")
			or not fields(recipients, RECIPIENT_FIELDS, "recipients")
			or not integer(recipients["revision"], "recipients.revision")):
		return false
	if recipients["revision"] != state["revision"]:
		return fail("recipients.revision", "The growth state has changed since battle start.")
	var by_unit: Dictionary = expected["context"]["party_by_unit"]
	if not _validate_profiles(context["party_by_unit"], by_unit):
		return false

	var owned_ids: Array = state["owned_lynxes"].keys()
	owned_ids.sort()
	var pairs := {}
	for unit_id in state["roster"]:
		pairs[unit_id] = state["links"][unit_id]
	if (recipients["owned_ids"] != owned_ids or recipients["linked_pairs"] != pairs
			or recipients["native_art_ids_by_unit"] != expected["native_art_ids_by_unit"]):
		return fail("recipients", "The frozen recipients do not match the starting growth state.")

	# The v1 validator uses limits per definition. Widen those for its structural checks,
	# then require the exact starting vitals per unit, including units with the same definition.
	var start_catalog := battle.duplicate(true)
	for unit_id in by_unit:
		var character_id: String = state["members"][unit_id]["character_id"]
		var stats: Dictionary = start_catalog["characters"][character_id]["stats"]
		for key in ["max_hp", "max_ap"]:
			stats[key] = maxi(stats[key], by_unit[unit_id]["stats"][key])
	var checked := Battle.validate_start(start, start_catalog)
	if checked["error"] != null:
		problem = checked["error"]
		return false
	var snapshot: Dictionary = checked["start"]
	if (snapshot["party"].size() != state["roster"].size()
			or snapshot["active_slots"] != _starting_slots(state)
			or snapshot["inventory"] != state["inventory"]):
		return fail("start", "The battle party, formation slots or inventory differ from the growth state.")
	for index in range(snapshot["party"].size()):
		var unit_id: String = state["roster"][index]
		var row: Dictionary = snapshot["party"][index]
		var member: Dictionary = state["members"][unit_id]
		if (row["unit_id"] != unit_id or row["lynx_id"] != pairs[unit_id]
				or row["character_id"] != member["character_id"] or row["hp"] != member["hp"] or row["ap"] != member["ap"]):
			return fail("start.party[%d]" % index, "The starting member differs from the growth state.")
	return true


func _validate_profiles(profiles: Variant, expected: Dictionary) -> bool:
	var path := "context.party_by_unit"
	if not fields(profiles, expected.keys(), path):
		return false
	if not same_keys(profiles, expected.keys()):
		return fail(path, "Expected profiles for exactly the starting roster.")
	for unit_id in expected:
		var profile: Variant = profiles[unit_id]
		var match_profile: Dictionary = expected[unit_id]
		var field: String = path + "." + unit_id
		if not fields(profile, match_profile.keys(), field):
			return false
		for key in ["lynx_instance_id", "job_id", "art_ids", "link_art_candidate_ids", "support_ids"]:
			if profile[key] != match_profile[key]:
				return fail(field + "." + key, "Profile differs from the starting growth state.")
		for key in ["sync", "link_gauge"]:
			var amount: int = match_profile[key]
			if not integer(profile[key], field + "." + key, amount, amount):
				return false
		if not fields(profile["stats"], Battle.STATS, field + ".stats"):
			return false
		for key in Battle.STATS:
			var amount: int = match_profile["stats"][key]
			if not integer(profile["stats"][key], field + ".stats." + key, amount, amount):
				return false
	return true


static func _starting_slots(state: Dictionary) -> Array:
	for unit_id in state["active_slots"]:
		if unit_id != null and state["members"][unit_id]["hp"] > 0:
			return state["active_slots"]
	var slots := [null, null, null, null]
	var index := 0
	for unit_id in state["roster"]:
		if state["members"][unit_id]["hp"] > 0:
			slots[index] = unit_id
			index += 1
			if index == slots.size():
				break
	return slots


func _validate_result(state: Dictionary, growth: Dictionary, start: Dictionary,
		context: Dictionary, result: Variant) -> bool:
	if (not fields(result, RESULT_FIELDS, "result")
			or not id(result["battle_id"], "result.battle_id")
			or not integer(result["attempt"], "result.attempt", 1, Battle.INT_MAX)
			or not fields(result["rewards"], ["character_exp"], "result.rewards")
			or not fields(result["lynx"], LYNX_FIELDS, "result.lynx")
			or not version(result["lynx"]["version"], "result.lynx.version")):
		return false
	if result["battle_id"] != start["battle_id"] or int(result["attempt"]) != int(start["attempt"]):
		return fail("result", "The result is for a different battle or attempt.")
	if result["outcome"] not in ["victory", "escaped"] or result["available_actions"] != ["return"]:
		return fail("result.available_actions", "Expected a victory or escape result with a return action.")

	var roster: Array = state["roster"]
	var lynx: Dictionary = result["lynx"]
	var gauges: Variant = lynx["link_gauge_by_unit"]
	var vitals: Variant = result["party_vitals"]
	var inventory: Variant = result["inventory"]
	var exp: Variant = result["rewards"]["character_exp"]
	if (not counts(gauges, roster, "result.lynx.link_gauge_by_unit", 0, growth["link_gauge_max"])
			or not fields(vitals, roster, "result.party_vitals")
			or not counts(inventory, state["inventory"], "result.inventory")
			or not counts(exp, roster, "result.rewards.character_exp")
			or not integer(lynx["learning_per_owned"], "result.lynx.learning_per_owned")
			or not integer(lynx["sync_per_pair"], "result.lynx.sync_per_pair")
			or not ids(lynx["experienced_unit_ids"], "result.lynx.experienced_unit_ids", roster)):
		return false
	if not same_keys(gauges, roster) or not same_keys(vitals, roster) or not same_keys(inventory, state["inventory"].keys()):
		return fail("result", "Expected the starting inventories and the exact roster in the result.")
	for unit_id in roster:
		var stats: Dictionary = context["party_by_unit"][unit_id]["stats"]
		var value: Variant = vitals[unit_id]
		var path: String = "result.party_vitals." + unit_id
		if (not fields(value, ["hp", "ap"], path)
				or not integer(value["hp"], path + ".hp", 0, stats["max_hp"])
				or not integer(value["ap"], path + ".ap", 0, stats["max_ap"])):
			return false
	for item_id in inventory:
		if inventory[item_id] > state["inventory"][item_id]:
			return fail("result.inventory." + item_id, "Final inventory exceeds the starting count.")
	return _validate_awards(roster, result["outcome"] == "victory", exp, lynx)


func _validate_awards(roster: Array, victory: bool, exp: Dictionary, lynx: Dictionary) -> bool:
	var experienced: Array = lynx["experienced_unit_ids"]
	if not victory:
		if exp.is_empty() and experienced.is_empty() and lynx["learning_per_owned"] == 0 and lynx["sync_per_pair"] == 0:
			return true
		return fail("result.rewards", "Escape cannot award growth or protocol experience.")
	if not same_keys(exp, roster):
		return fail("result.rewards.character_exp", "Expect EXP for every roster member.")
	var expected_order := []
	var award: Variant = exp[roster[0]]
	for unit_id in roster:
		if exp[unit_id] != award:
			return fail("result.rewards.character_exp." + unit_id, "All roster members must receive equal EXP.")
		if unit_id in experienced:
			expected_order.append(unit_id)
	return (experienced == expected_order
		or fail("result.lynx.experienced_unit_ids", "Experienced units must follow the starting roster order."))


static func _apply_vitals(state: Dictionary, result: Dictionary) -> void:
	for unit_id in state["roster"]:
		var member: Dictionary = state["members"][unit_id]
		var value: Dictionary = result["party_vitals"][unit_id]
		member["hp"] = int(value["hp"])
		member["ap"] = int(value["ap"])
		member["link_gauge"] = int(result["lynx"]["link_gauge_by_unit"][unit_id])
	state["inventory"] = {}
	for item_id in result["inventory"]:
		state["inventory"][item_id] = int(result["inventory"][item_id])


func _apply_rewards(state: Dictionary, growth: Dictionary, recipients: Dictionary, result: Dictionary) -> bool:
	var lynx: Dictionary = result["lynx"]
	for unit_id in state["roster"]:
		var member: Dictionary = state["members"][unit_id]
		var total: int = member["exp"] + int(result["rewards"]["character_exp"][unit_id])
		if not integer(total, "members.%s.exp" % unit_id):
			return false
		member["exp"] = total
		if lynx["sync_per_pair"] > 0:
			var instance_id: String = recipients["linked_pairs"][unit_id]
			var sync: Dictionary = state["sync"].get_or_add(unit_id, {})
			sync[instance_id] = mini(growth["sync_max"], sync.get(instance_id, 0) + int(lynx["sync_per_pair"]))

	for instance_id in recipients["owned_ids"]:
		var instance: Dictionary = state["owned_lynxes"][instance_id]
		var total: int = instance["learning"] + int(lynx["learning_per_owned"])
		if not integer(total, "owned_lynxes.%s.learning" % instance_id):
			return false
		instance["learning"] = total

	for unit_id in lynx["experienced_unit_ids"]:
		var instance: Dictionary = state["owned_lynxes"][recipients["linked_pairs"][unit_id]]
		_learn_protocols(state["members"][unit_id], instance["species_id"], recipients["native_art_ids_by_unit"][unit_id], growth)
	return true


static func _learn_protocols(member: Dictionary, species_id: String, native_arts: Array, growth: Dictionary) -> void:
	for art_id in native_arts:
		var protocol: Dictionary = growth["protocols"].get(art_id, {})
		if protocol.is_empty() or art_id in member["learned_art_ids"] or species_id not in protocol["source_species_ids"]:
			continue
		var wins: int = member["protocol_wins"].get(art_id, 0) + 1
		member["protocol_wins"][art_id] = wins
		if wins == protocol["victories_required"]:
			member["learned_art_ids"].append(art_id)
