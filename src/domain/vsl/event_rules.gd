extends RefCounted

const Data := preload("res://src/data/vsl/content_validation.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const PRESENTATION_STEPS := ["dialogue", "show_cg", "play_effect"]


static func select(trigger: Dictionary, state: Dictionary, events: Dictionary) -> Variant:
	var best := {}
	for event: Dictionary in events.values():
		if event["map_id"] != trigger["map_id"] or not _matches(event["trigger"], trigger):
			continue
		if state["completed_event_ids"].has(event["id"]) or not Data.conditions_met(event["conditions"], state):
			continue
		if (best.is_empty() or event["priority"] > best["priority"]
				or (event["priority"] == best["priority"] and event["id"] < best["id"])):
			best = event
	return best.get("id")


static func _matches(definition: Dictionary, trigger: Dictionary) -> bool:
	if definition["kind"] != trigger.get("kind"):
		return false
	match definition["kind"]:
		"enter_cell":
			return Data.cell_key(definition["cell"]) == Data.cell_key(trigger["cell"])
		"map_entered", "interact":
			return definition["source_id"] == trigger["source_id"]
	return false


static func nearest_target(frame: Dictionary, position: Array, radius: float) -> String:
	var nearest := ""
	var limit := radius * radius
	for id: String in frame["interaction_targets"]:
		var cell: Array = frame["interaction_targets"][id]["cell"]
		var dx: float = position[0] - (cell[0] + 0.5)
		var dy: float = position[1] - (cell[1] + 0.5)
		var distance := dx * dx + dy * dy
		if distance < limit or (distance == limit and (nearest.is_empty() or id < nearest)):
			nearest = id
			limit = distance
	return nearest


static func set_map_state(state: Dictionary, step: Dictionary, bundle: Dictionary) -> void:
	var map_id: String = step["map_id"]
	var target_id: String = step["target_id"]
	var selected: String = step["variant_id"]
	var maps: Dictionary = state["map_deltas"]
	var deltas: Dictionary = maps.get(map_id, {})
	for target: Dictionary in bundle["tables"]["maps"][map_id]["state_targets"]:
		if target["id"] == target_id:
			if selected == target["default_variant_id"]:
				deltas.erase(target_id)
			else:
				deltas[target_id] = selected
			break
	if deltas.is_empty():
		maps.erase(map_id)
	else:
		maps[map_id] = deltas


static func grant_reward(state: Dictionary, reward_id: String, bundle: Dictionary) -> Variant:
	var ledger: Dictionary = state["claimed_reward_ids"]
	if ledger.has(reward_id):
		return null
	var tables: Dictionary = bundle["tables"]
	var reward: Dictionary = tables["rewards"][reward_id]
	var growth: Dictionary = state["growth"]
	var inventory: Dictionary = growth["inventory"]
	var equipment: Dictionary = growth["equipment_instances"]
	for id in reward["item_counts"]:
		if int(inventory.get(id, 0)) + int(reward["item_counts"][id]) > Data.MAX_INT:
			return Data.error("invalid_reward", "rewards." + reward_id, "Item count would overflow.")
	for row: Dictionary in reward["equipment"]:
		if equipment.has(row["instance_id"]):
			return Data.error("invalid_reward", "rewards." + reward_id, "Equipment instance already exists.")
	if growth["revision"] >= Data.MAX_INT:
		return Data.error("revision_exhausted", "state.growth.revision", "Growth revision cannot advance.")
	for id in reward["item_counts"]:
		inventory[id] = int(inventory.get(id, 0)) + int(reward["item_counts"][id])
	for row: Dictionary in reward["equipment"]:
		equipment[row["instance_id"]] = {
			"definition_id": tables["equipment"][row["equipment_id"]]["catalog_equipment_id"],
			"affixes": row["affixes"].duplicate(true)}
	growth["revision"] += 1
	ledger[reward_id] = true
	return null


static func checkpoint_matches(state: Dictionary, checkpoint: Dictionary, landing: Dictionary) -> bool:
	var location: Dictionary = state["location"]
	return (location["map_id"] == landing["map_id"]
		and State.location_cell(location) == State.location_cell(landing)
		and Data.conditions_met(checkpoint["conditions"], state))
