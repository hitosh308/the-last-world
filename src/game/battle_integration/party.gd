extends RefCounted

const Validation := preload("res://src/data/battle/battle_validation.gd")
const START_PATH := "res://data/battle/start_two.json"
const MAX_EXP := 9223372036854775807


static func initial(catalog: Dictionary) -> Dictionary:
	var json: Variant = JSON.parse_string(FileAccess.get_file_as_string(START_PATH))
	if not json is Dictionary:
		return {}
	var checked := Validation.validate_start(json, catalog)
	if checked["error"] != null:
		return {}
	var party := checked["start"] as Dictionary
	party["exp"] = {}
	for member: Dictionary in party["party"]:
		party["exp"][member["unit_id"]] = 0
	return party


static func battle_start(party: Dictionary, formation_id: String, battle_id: String) -> Dictionary:
	var data := party.duplicate(true)
	data.erase("exp")
	data["formation_id"] = formation_id
	data["battle_id"] = battle_id
	data["attempt"] = 1
	var slots: Array = data["active_slots"]
	var living: Array = []
	var active_alive := false
	for member: Dictionary in data["party"]:
		if member["hp"] > 0:
			living.append(member["unit_id"])
			active_alive = active_alive or member["unit_id"] in slots
	if not active_alive:
		slots.fill(null)
		for index in mini(living.size(), slots.size()):
			slots[index] = living[index]
	return data


static func valid_checkpoint(value: Variant, catalog: Dictionary) -> bool:
	if not value is Dictionary or not value.get("exp") is Dictionary:
		return false
	var checked := Validation.validate_start(value, catalog)
	return checked["error"] == null and _valid_exp(value["exp"], value["party"])


static func apply_result(party: Dictionary, catalog: Dictionary, result: Dictionary) -> Dictionary:
	var victory: bool = result.get("outcome") == "victory"
	if not victory and result.get("outcome") != "escaped":
		return {}
	var vitals: Variant = result.get("party_vitals")
	var inventory: Variant = result.get("inventory")
	var rewards: Variant = result.get("rewards")
	if not vitals is Dictionary or not inventory is Dictionary or not rewards is Dictionary:
		return {}
	var exp: Variant = rewards.get("character_exp")
	if not exp is Dictionary or vitals.size() != party["party"].size() \
			or inventory.size() != party["inventory"].size():
		return {}
	if (victory and not _valid_exp(exp, party["party"])) or (not victory and not exp.is_empty()):
		return {}

	var updated := party.duplicate(true)
	var award := -1
	for member: Dictionary in updated["party"]:
		var id: String = member["unit_id"]
		var value: Variant = vitals.get(id)
		var stats: Dictionary = catalog["characters"][member["character_id"]]["stats"]
		if not value is Dictionary or not _within(value.get("hp"), stats["max_hp"]) \
				or not _within(value.get("ap"), stats["max_ap"]):
			return {}
		member["hp"] = value["hp"]
		member["ap"] = value["ap"]
		if victory:
			var gain: int = exp[id]
			if (award >= 0 and award != gain) or gain > MAX_EXP - updated["exp"][id]:
				return {}
			award = gain
			updated["exp"][id] += gain
	for id: String in party["inventory"]:
		if not _within(inventory.get(id), MAX_EXP):
			return {}
	updated["inventory"] = inventory.duplicate()
	return updated


static func _valid_exp(exp: Dictionary, members: Array) -> bool:
	if exp.size() != members.size():
		return false
	for member: Dictionary in members:
		if not _within(exp.get(member["unit_id"]), MAX_EXP):
			return false
	return true


static func _within(value: Variant, maximum: int) -> bool:
	return value is int and value >= 0 and value <= maximum
