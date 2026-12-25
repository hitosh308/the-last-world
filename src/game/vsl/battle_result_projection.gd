extends RefCounted

const Data := preload("res://src/data/vsl/content_validation.gd")
const Battle := preload("res://src/data/battle/battle_validation.gd")
const Rules := preload("res://src/domain/lynx/growth_rules.gd")


## Project the prepared state and its actual drops using the existing growth facts.
static func build(identity: Dictionary, kind: String, before: Dictionary,
		candidate: Dictionary, catalogs: Dictionary) -> Dictionary:
	var after: Dictionary = candidate["state"]
	var growth: Dictionary = catalogs["growth"]
	var battle: Dictionary = catalogs["battle"]
	var members := []
	for unit_id: String in before["roster"]:
		var character_id: String = before["members"][unit_id]["character_id"]
		var previous := Rules.member_facts(unit_id, before, growth, battle)
		var current := Rules.member_facts(unit_id, after, growth, battle)
		var instance_id: String = previous["instance_id"]
		members.append({
			"unit_id": unit_id, "character_id": character_id, "lynx_instance_id": instance_id,
			"pair_id": {"unit_id": unit_id, "lynx_instance_id": instance_id},
			"standby": unit_id not in before["active_slots"],
			"exp_gained": after["members"][unit_id]["exp"] - before["members"][unit_id]["exp"],
			"sync_gained": current["sync"] - previous["sync"],
			"level_before": previous["level"], "level_after": current["level"],
			"stat_changes": _stat_changes(previous["stats"], current["stats"]),
		})
	var lynxes := {}
	var instance_ids: Array = before["owned_lynxes"].keys()
	instance_ids.sort()
	for instance_id: String in instance_ids:
		var previous: Dictionary = before["owned_lynxes"][instance_id]
		var current: Dictionary = after["owned_lynxes"][instance_id]
		lynxes[instance_id] = {
			"lynx_instance_id": instance_id, "species_id": previous["species_id"],
			"learning_gained": current["learning"] - previous["learning"],
			"version_before": Rules.stage(previous, growth), "version_after": Rules.stage(current, growth),
		}
	var view := identity.merged({"kind": kind, "outcome": "victory", "members": members,
		"lynxes": lynxes, "equipment_drops": candidate["equipment_drops"]})
	Data.freeze(view)
	return view


static func _stat_changes(before: Dictionary, after: Dictionary) -> Array:
	var changes := []
	for stat: String in Battle.STATS:
		if before[stat] != after[stat]:
			changes.append({"stat": stat, "before": before[stat], "after": after[stat]})
	return changes
