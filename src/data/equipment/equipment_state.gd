extends "res://src/data/lynx/value_reader.gd"

const Loadout := preload("res://src/domain/equipment/loadout.gd")
const INSTANCE_FIELDS := ["definition_id", "affixes"]
const AFFIX_FIELDS := ["id", "value"]


func normalize_instances(instances: Variant, catalog: Dictionary) -> bool:
	if not fields(instances, [], "equipment_instances") or not ids(instances.keys(), "equipment_instances"):
		return false
	for instance_id in instances:
		var path := "equipment_instances.%s" % instance_id
		var row: Variant = instances[instance_id]
		if (not fields(row, INSTANCE_FIELDS, path)
				or not known_id(row["definition_id"], catalog["definitions"], path + ".definition_id")):
			return false
		var definition: Dictionary = catalog["definitions"][row["definition_id"]]
		if not _affixes(row["affixes"], definition["affix_ids"], catalog["affixes"], path + ".affixes"):
			return false
		keep(row, INSTANCE_FIELDS)
	return true


func _affixes(rolled: Variant, available: Array, definitions: Dictionary, path: String) -> bool:
	if not rolled is Array:
		return fail(path, "Expected an affix array.")
	var seen := {}
	for index in range(rolled.size()):
		var affix: Variant = rolled[index]
		var field := "%s[%d]" % [path, index]
		if (not fields(affix, AFFIX_FIELDS, field)
				or not known_id(affix["id"], available, field + ".id")):
			return false
		var affix_id: String = affix["id"]
		if seen.has(affix_id):
			return fail(field + ".id", "Duplicate affix ID.")
		var definition: Dictionary = definitions[affix_id]
		if not integer(affix["value"], field + ".value", definition["min"], definition["max"]):
			return false
		seen[affix_id] = true
		keep(affix, AFFIX_FIELDS)
		affix["value"] = int(affix["value"])
	return true


## Job eligibility can change after equipping. Only ownership, slot type and uniqueness are permanent.
func normalize_slots(value: Variant, instances: Dictionary, catalog: Dictionary, occupied: Dictionary,
		path: String) -> Variant:
	if not fields(value, Loadout.SLOTS.keys(), path):
		return null
	if not same_keys(value, Loadout.SLOTS.keys()):
		fail(path, "Expected exactly the four equipment slots.")
		return null
	var slots := Loadout.empty_slots()
	for slot_id in slots:
		var instance_id: Variant = value[slot_id]
		if instance_id == null:
			continue
		var slot_path: String = path + "." + slot_id
		if not known_id(instance_id, instances, slot_path):
			return null
		var definition: Dictionary = catalog["definitions"][instances[instance_id]["definition_id"]]
		if definition["type"] != Loadout.SLOTS[slot_id] or occupied.has(instance_id):
			fail(slot_path, "Equipment is in the wrong slot or is equipped more than once.")
			return null
		occupied[instance_id] = true
		slots[slot_id] = instance_id
	return slots
