extends RefCounted

const Data := preload("res://src/data/vsl/content_validation.gd")
const Growth := preload("res://src/domain/lynx/growth_domain.gd")


static func initial(preset_id: String, bundle: Dictionary) -> Dictionary:
	var preset := _preset(preset_id, "initial", bundle)
	if preset.is_empty():
		return _invalid("invalid_reference", "party.preset_id", "Unknown initial party preset.")
	return _validate(Data.preset_validation_input(preset, bundle["tables"]), bundle)


static func join(growth: Dictionary, preset_id: String, bundle: Dictionary) -> Dictionary:
	var preset := _preset(preset_id, "join", bundle)
	if preset.is_empty():
		return _invalid("invalid_reference", "party.preset_id", "Unknown join party preset.")
	var checked := _validate(growth, bundle)
	if checked["error"] != null:
		return checked
	var candidate: Dictionary = checked["state"]
	if candidate["revision"] >= Data.MAX_INT:
		return _invalid("revision_exhausted", "growth.revision", "Growth revision cannot advance.")

	# ContentLoader validates the individual preset. Check collisions with the current party before merging.
	var additions := Data.preset_validation_input(preset, bundle["tables"])
	var character_ids := {}
	for member: Dictionary in candidate["members"].values():
		character_ids[member["character_id"]] = true
	for unit: String in additions["roster"]:
		if (candidate["members"].has(unit)
				or character_ids.has(additions["members"][unit]["character_id"])):
			return _invalid("duplicate_id", "growth.members." + unit, "The person is already in the party.")
	for key in ["owned_lynxes", "equipment_instances"]:
		for id: String in additions[key]:
			if candidate[key].has(id):
				return _invalid("duplicate_id", "growth.%s.%s" % [key, id], "The instance ID is already owned.")
	var waiting: Array[String] = []
	for index in range(4):
		var unit: Variant = additions["active_slots"][index]
		if unit == null:
			continue
		if candidate["active_slots"][index] != null:
			if not preset.get("allow_slot_fallback", false):
				return _invalid("slot_occupied", "growth.active_slots[%d]" % index, "The battle slot is already occupied.")
			waiting.append(unit)
		else:
			candidate["active_slots"][index] = unit
	for unit: String in waiting:
		var index: int = candidate["active_slots"].find(null)
		if index == -1:
			break
		candidate["active_slots"][index] = unit
	for id: String in additions["inventory"]:
		var count: int = candidate["inventory"].get(id, 0) + int(additions["inventory"][id])
		if count > Data.MAX_INT:
			return _invalid("invalid_state", "growth.inventory." + id, "The combined count exceeds the inventory limit.")
		candidate["inventory"][id] = count
	for key in ["members", "owned_lynxes", "links", "sync", "equipment_instances"]:
		candidate[key].merge(additions[key])
	candidate["roster"].append_array(additions["roster"])
	candidate["revision"] += 1
	return _validate(candidate, bundle)


static func _preset(id: String, kind: String, bundle: Dictionary) -> Dictionary:
	var preset: Dictionary = bundle["tables"]["party_presets"].get(id, {})
	return preset if preset.get("kind") == kind else {}


static func _validate(state: Dictionary, bundle: Dictionary) -> Dictionary:
	if state.get("version") != 2:
		return _invalid("invalid_state", "growth.version", "Expected growth state v2.")
	var catalogs: Dictionary = bundle["catalogs"]
	var checked := Growth.validate_state(state, catalogs["growth"], catalogs["battle"])
	if checked["error"] == null and not Data.has_living_member(checked["state"]):
		return _invalid("invalid_state", "growth.active_slots", "At least one active member must be alive.")
	return checked


static func _invalid(code: String, path: String, message: String) -> Dictionary:
	return {"state": null, "error": Data.error(code, path, message)}
