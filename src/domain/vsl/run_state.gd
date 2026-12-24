extends RefCounted

const Data := preload("res://src/data/vsl/content_validation.gd")
const Growth := preload("res://src/data/lynx/growth_state.gd")
const FIELDS := ["revision", "location", "checkpoint_id", "scenario_node_id", "flags",
	"completed_event_ids", "claimed_reward_ids", "map_deltas", "encounter_serial", "growth"]


## VSL uses dictionaries with true values as runtime ID sets. A save codec can encode sorted keys.
static func initial(growth: Variant, bundle: Dictionary) -> Dictionary:
	var checkpoint: String = bundle["entry_checkpoint_id"]
	return validate({
		"revision": 0, "location": checkpoint_location(checkpoint, bundle),
		"checkpoint_id": checkpoint, "scenario_node_id": bundle["initial_scenario_node_id"],
		"flags": Data.default_flags(bundle), "completed_event_ids": {}, "claimed_reward_ids": {},
		"map_deltas": {}, "encounter_serial": 0, "growth": growth,
	}, bundle)


static func checkpoint_location(id: String, bundle: Dictionary) -> Dictionary:
	var tables: Dictionary = bundle["tables"]
	var checkpoint: Dictionary = tables["checkpoints"][id]
	var map_id: String = checkpoint["map_id"]
	for spawn: Dictionary in tables["maps"][map_id]["spawns"]:
		if spawn["id"] == checkpoint["spawn_id"]:
			return {"map_id": map_id, "position_cell": [spawn["cell"][0] + 0.5, spawn["cell"][1] + 0.5],
				"facing": spawn["facing"]}
	return {}


static func at_checkpoint(state: Dictionary, bundle: Dictionary) -> bool:
	var expected := checkpoint_location(state["checkpoint_id"], bundle)
	var actual: Dictionary = state["location"]
	return actual["map_id"] == expected["map_id"] and location_cell(actual) == location_cell(expected)


static func location_cell(location: Dictionary) -> Vector2i:
	var position: Array = location["position_cell"]
	return Vector2i(floori(position[0]), floori(position[1]))


static func validate(candidate: Variant, bundle: Dictionary) -> Dictionary:
	if not candidate is Dictionary or not candidate.has_all(FIELDS) or candidate.size() != FIELDS.size():
		return _invalid("state", "Expected all RunState fields.")
	for key in ["revision", "encounter_serial"]:
		if not Data.integer(candidate[key], 0):
			return _invalid("state." + key, "Expected a nonnegative integer.")
	var tables: Dictionary = bundle["tables"]
	if not tables["checkpoints"].has(candidate["checkpoint_id"]):
		return _invalid("state.checkpoint_id", "Unknown checkpoint.")
	if not tables["scenario_nodes"].has(candidate["scenario_node_id"]):
		return _invalid("state.scenario_node_id", "Unknown scenario node.")
	var flags: Variant = candidate["flags"]
	if not flags is Dictionary or flags.size() != tables["flag_defs"].size():
		return _invalid("state.flags", "Expected one value for each flag definition.")
	for id in tables["flag_defs"]:
		if not flags.has(id) or not Data.flag_value(tables["flag_defs"][id], flags[id]):
			return _invalid("state.flags." + str(id), "Invalid flag value.")
	var sets := _validate_ledgers(candidate, tables)
	if sets["error"] != null:
		return sets
	var deltas := _checked_deltas(candidate["map_deltas"], tables["maps"])
	if deltas["error"] != null:
		return deltas
	var location := validate_location(candidate["location"], deltas["value"], bundle)
	if location["error"] != null:
		return location
	var checkpoint: Dictionary = tables["checkpoints"][candidate["checkpoint_id"]]
	if not Data.conditions_met(checkpoint["conditions"], candidate):
		return _invalid("state.checkpoint_id", "Committed state does not meet the checkpoint conditions.")
	if not candidate["growth"] is Dictionary or candidate["growth"].get("version") != 2:
		return _invalid("state.growth.version", "Expected growth state v2.")
	var catalogs: Dictionary = bundle["catalogs"]
	# The catalogs have already been validated and include the selected equipment catalog.
	var growth := Growth.validate(candidate["growth"], catalogs["growth"], catalogs["battle"])
	if growth["error"] != null:
		return _invalid("state.growth." + str(growth["error"]["path"]), growth["error"]["message"])
	if not Data.has_living_member(growth["state"]):
		return _invalid("state.growth.active_slots", "At least one active member must be alive.")
	var state: Dictionary = candidate.duplicate(true)
	state["revision"] = int(state["revision"])
	state["encounter_serial"] = int(state["encounter_serial"])
	state["location"] = location["value"]
	state["map_deltas"] = deltas["value"]
	state["growth"] = growth["state"]
	for id in tables["flag_defs"]:
		if tables["flag_defs"][id]["type"] == "int":
			state["flags"][id] = int(state["flags"][id])
	return {"value": state, "error": null}


static func validate_location(location: Variant, deltas: Dictionary, bundle: Dictionary) -> Dictionary:
	if (not location is Dictionary or location.size() != 3
			or not location.has_all(["map_id", "position_cell", "facing"])):
		return _invalid("state.location", "Expected map, position and facing.")
	var map_id: Variant = location["map_id"]
	var maps: Dictionary = bundle["tables"]["maps"]
	if not maps.has(map_id):
		return _invalid("state.location.map_id", "Unknown map.")
	if location["facing"] not in Data.DIRECTIONS:
		return _invalid("state.location.facing", "Unknown direction.")
	var pos: Variant = location["position_cell"]
	if not pos is Array or pos.size() != 2 or not Data.number(pos[0]) or not Data.number(pos[1]):
		return _invalid("state.location.position_cell", "Expected two finite coordinates.")
	var map: Dictionary = maps[map_id]
	if pos[0] < 0 or pos[0] >= map["width_cells"] or pos[1] < 0 or pos[1] >= map["height_cells"]:
		return _invalid("state.location.position_cell", "Position is outside the map.")
	var cell := location_cell(location)
	if Data.blocked(map, cell, deltas.get(map_id, {})):
		return _invalid("state.location.position_cell", "Position is blocked by the map state.")
	return {"value": location.duplicate(true), "error": null}


static func _validate_ledgers(state: Dictionary, tables: Dictionary) -> Dictionary:
	var completed: Variant = state["completed_event_ids"]
	var claimed: Variant = state["claimed_reward_ids"]
	if not completed is Dictionary or not claimed is Dictionary:
		return _invalid("state", "Event and reward ledgers must be ID sets.")
	for id in completed:
		if not completed[id] is bool or not completed[id] or not tables["events"].has(id) or tables["events"][id]["repeat"] != "once":
			return _invalid("state.completed_event_ids." + str(id), "Expected a completed once event.")
	var earned := {}
	for event: Dictionary in tables["events"].values():
		for step: Dictionary in event["steps"]:
			var id: String
			match step["kind"]:
				"battle": id = "fixed:" + str(step["fixed_placement_id"])
				"grant_reward": id = step["reward_id"]
				_: continue
			if completed.has(event["id"]):
				earned[id] = true
			if claimed.has(id) != completed.has(event["id"]):
				return _invalid("state.claimed_reward_ids." + id, "Reward and owning event must be committed together.")
	for id in claimed:
		if not claimed[id] is bool or not claimed[id] or not earned.has(id):
			return _invalid("state.claimed_reward_ids." + str(id), "Unknown reward or fixed victory.")
	return {"error": null}


static func _checked_deltas(value: Variant, maps: Dictionary) -> Dictionary:
	if not value is Dictionary:
		return _invalid("state.map_deltas", "Expected map deltas.")
	var result := {}
	for map_id in value:
		var path := "state.map_deltas." + str(map_id)
		if not maps.has(map_id) or not value[map_id] is Dictionary:
			return _invalid(path, "Unknown map or invalid delta object.")
		var targets := {}
		for target: Dictionary in maps[map_id]["state_targets"]:
			targets[target["id"]] = target
		var canonical := {}
		for target_id in value[map_id]:
			var field := path + "." + str(target_id)
			if not targets.has(target_id):
				return _invalid(field, "Unknown state target.")
			var target: Dictionary = targets[target_id]
			var selected: Variant = value[map_id][target_id]
			if not target["variants"].any(func(variant: Dictionary) -> bool: return variant["id"] == selected):
				return _invalid(field, "Unknown state variant.")
			if selected != target["default_variant_id"]:
				canonical[target_id] = selected
		if not canonical.is_empty():
			result[map_id] = canonical
	return {"value": result, "error": null}


static func _invalid(path: String, message: String) -> Dictionary:
	return {"value": null, "error": Data.error("invalid_state", path, message)}
