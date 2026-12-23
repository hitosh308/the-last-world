extends RefCounted

const Loadout := preload("res://src/domain/equipment/loadout.gd")
const Rules := preload("res://src/domain/lynx/growth_rules.gd")
const Battle := preload("res://src/data/battle/battle_validation.gd")


static func build(state: Dictionary, growth: Dictionary, battle: Dictionary, editable: bool) -> Dictionary:
	var instances: Dictionary = state["equipment_instances"]
	var catalog: Dictionary = growth["equipment"]
	var equipped := Loadout.equipped_ids(state["members"])
	var ordered := instances.keys()
	ordered.sort_custom(func(a: String, b: String) -> bool:
		var first: String = instances[a]["definition_id"]
		var second: String = instances[b]["definition_id"]
		return a < b if first == second else first < second
	)
	var members := {}
	var lock_reason: Variant = null if editable else "battle_active"
	for unit_id: String in state["members"]:
		var slots: Dictionary = state["members"][unit_id]["equipment_slots"]
		var facts := Rules.member_facts(unit_id, state, growth, battle)
		var slot_views := []
		for slot_id: String in Loadout.SLOTS:
			var current_id: Variant = slots[slot_id]
			var current: Variant = null
			var candidates := []
			if current_id != null:
				var definition: Dictionary = catalog["definitions"][instances[current_id]["definition_id"]]
				var reason: Variant = null if Loadout.is_compatible(definition, facts["job_id"]) else "incompatible_equipment"
				current = _item(current_id, instances, catalog, reason)
				candidates.append(_candidate(null, null, lock_reason,
					_stat_changes(unit_id, state, growth, battle, facts["stats"], slots, slot_id, null, lock_reason)))
			for instance_id: String in ordered:
				var definition: Dictionary = catalog["definitions"][instances[instance_id]["definition_id"]]
				if instance_id == current_id or definition["type"] != Loadout.SLOTS[slot_id]:
					continue
				var reason: Variant = lock_reason
				if editable:
					reason = Loadout.equip_reason(slot_id, instance_id, instances, catalog, equipped, facts["job_id"])
				candidates.append(_candidate(instance_id, _item(instance_id, instances, catalog, reason), reason,
					_stat_changes(unit_id, state, growth, battle, facts["stats"], slots, slot_id, instance_id, reason)))
			slot_views.append({"slot_id": slot_id, "current": current, "enabled": editable,
				"reason": lock_reason, "candidates": candidates})
		members[unit_id] = {"slots": slot_views}
	return {"members": members}


static func _item(instance_id: String, instances: Dictionary, catalog: Dictionary, reason: Variant) -> Dictionary:
	var instance: Dictionary = instances[instance_id]
	var definition: Dictionary = catalog["definitions"][instance["definition_id"]]
	var affixes := []
	for affix: Dictionary in instance["affixes"]:
		var entry: Dictionary = catalog["affixes"][affix["id"]]
		affixes.append({"id": affix["id"], "label": entry["label"], "stat": entry["stat"], "value": affix["value"]})
	return {
		"instance_id": instance_id, "definition_id": instance["definition_id"], "label": definition["label"],
		"rarity": definition["rarity"], "enabled": reason == null, "reason": reason,
		"base_modifiers": definition["base_modifiers"].duplicate(), "affixes": affixes,
	}


static func _candidate(instance_id: Variant, item: Variant, reason: Variant, changes: Array) -> Dictionary:
	return {"instance_id": instance_id, "item": item, "enabled": reason == null,
		"reason": reason, "stat_changes": changes}


static func _stat_changes(unit_id: String, state: Dictionary, growth: Dictionary, battle: Dictionary,
		before: Dictionary, slots: Dictionary, slot_id: String, instance_id: Variant, reason: Variant) -> Array:
	if reason != null:
		return []
	var equipped := slots.duplicate()
	equipped[slot_id] = instance_id
	var after: Dictionary = Rules.member_facts(unit_id, state, growth, battle, equipped)["stats"]
	var changes := []
	for stat in Battle.STATS:
		if before[stat] != after[stat]:
			changes.append({"stat": stat, "before": before[stat], "after": after[stat]})
	return changes
