extends "res://tests/lynx/ui/mock_growth_port.gd"
## GrowthView v2 fixtures. Preview totals are supplied independently of the item descriptions.

const SLOT_IDS := ["weapon", "armor", "accessory_1", "accessory_2"]
const SLOT_ITEMS := {
	"weapon": ["flame-sword", "iron-01", "iron-02", "mail-01"],
	"armor": ["mail-01"],
	"accessory_1": ["ring-01"],
	"accessory_2": ["ring-01"],
}
const ITEMS := {
	"flame-sword": {"definition_id": "flame_sword", "label": "Flame Sword", "rarity": "Rare",
		"base_modifiers": {"physical_attack": 8},
		"affixes": [{"id": "warmth", "label": "Warmth", "stat": "art_resistance", "value": 2}]},
	"iron-01": {"definition_id": "iron_sword", "label": "Iron Sword", "rarity": "Common",
		"base_modifiers": {"physical_attack": 4},
		"affixes": [{"id": "swift", "label": "Swift", "stat": "speed", "value": 2}]},
	"iron-02": {"definition_id": "iron_sword", "label": "Iron Sword", "rarity": "Common",
		"base_modifiers": {"physical_attack": 4},
		"affixes": [{"id": "heavy", "label": "Heavy", "stat": "physical_attack", "value": 2},
			{"id": "weight", "label": "Weight", "stat": "speed", "value": -1}]},
	"mail-01": {"definition_id": "chain_mail", "label": "Chain Mail", "rarity": "Common",
		"base_modifiers": {"physical_defense": 4}, "affixes": []},
	"ring-01": {"definition_id": "copper_ring", "label": "Copper Ring", "rarity": "Common",
		"base_modifiers": {"max_ap": 2}, "affixes": []},
}
const PREVIEW_TOTALS := {
	ROWAN: {
		"weapon": {
			null: {"physical_attack": 33, "speed": 19},
			"flame-sword": {"physical_attack": 33, "speed": 19},
			"iron-01": {"physical_attack": 37, "speed": 21},
			"iron-02": {"physical_attack": 39, "speed": 18},
		},
		"armor": {null: {"physical_defense": 15}, "mail-01": {"physical_defense": 19}},
		"accessory_1": {null: {"max_ap": 10}, "ring-01": {"max_ap": 12}},
		"accessory_2": {null: {"max_ap": 10}, "ring-01": {"max_ap": 12}},
	},
	MIRA: {
		"weapon": {
			null: {"physical_attack": 15, "speed": 12},
			"iron-01": {"physical_attack": 19, "speed": 14},
			"iron-02": {"physical_attack": 21, "speed": 11},
		},
		"armor": {null: {"physical_defense": 10}, "mail-01": {"physical_defense": 14}},
		"accessory_1": {null: {"max_ap": 20}, "ring-01": {"max_ap": 22}},
		"accessory_2": {null: {"max_ap": 20}, "ring-01": {"max_ap": 22}},
	},
}

var version := 2
var locked_slot := ""
var _equipped := {
	ROWAN: {"weapon": "flame-sword", "armor": null, "accessory_1": null, "accessory_2": null},
	MIRA: {"weapon": null, "armor": "mail-01", "accessory_1": null, "accessory_2": null},
}


func get_view() -> Dictionary:
	var value := super.get_view()
	value["version"] = version
	if version != 2:
		return value
	var equipment := {}
	for member: Dictionary in value["members"]:
		member["equipment"] = []
		var unit: String = member["unit_id"]
		var slots: Array[Dictionary] = []
		for slot: String in SLOT_IDS:
			var current: Variant = _equipped[unit][slot]
			var candidates: Array[Dictionary] = []
			if current != null:
				candidates.append(_candidate(unit, slot, current, null))
			for id: String in SLOT_ITEMS[slot]:
				if id != current:
					candidates.append(_candidate(unit, slot, current, id))
			var reason: Variant = null
			if not editable:
				reason = "battle_active"
			elif slot == locked_slot:
				reason = "invalid_equipment_slot"
			slots.append({"slot_id": slot, "current": _item(current), "enabled": reason == null,
				"reason": reason, "candidates": candidates})
			if current != null:
				member["stats"].merge(PREVIEW_TOTALS[unit][slot][current], true)
		equipment[unit] = {"slots": slots}
	value["equipment"] = {"members": equipment}
	return value


func submit(command: Dictionary) -> Dictionary:
	if command["action"] != "set_equipment":
		return super.submit(command)
	submit_calls += 1
	calls.append(command.duplicate(true))
	if command["view_id"] != view_id:
		return _reply("stale_view")
	if command["revision"] != revision:
		return _reply("stale_revision")
	if not editable:
		return _reply("battle_active")
	var unit: String = command["unit_id"]
	var slot: String = command["slot_id"]
	var instance: Variant = command["instance_id"]
	if unit not in _equipped or slot not in SLOT_IDS or slot == locked_slot:
		return _reply("invalid_equipment_slot")
	var reason: Variant = _candidate_reason(unit, slot, instance)
	if reason != null:
		return _reply(reason)
	if _equipped[unit][slot] != instance:
		_equipped[unit][slot] = instance
		revision += 1
	return _reply()


func _item(id: Variant) -> Variant:
	if id == null:
		return null
	var result: Dictionary = ITEMS[id].duplicate(true)
	result["instance_id"] = id
	result["enabled"] = id != "flame-sword"
	result["reason"] = null if result["enabled"] else "incompatible_equipment"
	return result


func _candidate(unit: String, slot: String, current: Variant, id: Variant) -> Dictionary:
	var reason: Variant = _candidate_reason(unit, slot, id)
	var changes: Array[Dictionary] = []
	if reason == null:
		var totals: Dictionary = PREVIEW_TOTALS[unit][slot]
		for stat: String in totals[current]:
			if totals[current][stat] != totals[id][stat]:
				changes.append({"stat": stat, "before": totals[current][stat], "after": totals[id][stat]})
	return {"instance_id": id, "item": _item(id), "enabled": reason == null,
		"reason": reason, "stat_changes": changes}


func _candidate_reason(unit: String, slot: String, id: Variant) -> Variant:
	if id == null:
		return null
	if id not in ITEMS:
		return "equipment_not_owned"
	if id not in SLOT_ITEMS[slot] or (slot == "weapon" and id == "mail-01"):
		return "wrong_equipment_slot"
	for owner: String in _equipped:
		for other: String in _equipped[owner]:
			if _equipped[owner][other] == id and (owner != unit or other != slot):
				return "equipment_in_use"
	return "incompatible_equipment" if id == "flame-sword" else null
