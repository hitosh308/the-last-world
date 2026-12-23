extends RefCounted

const Values := preload("res://src/data/lynx/value_reader.gd")
const SLOTS := {
	"weapon": "weapon", "armor": "armor",
	"accessory_1": "accessory", "accessory_2": "accessory",
}


static func empty_slots() -> Dictionary:
	var slots := {}
	for slot_id in SLOTS:
		slots[slot_id] = null
	return slots


static func equipped_ids(members: Dictionary) -> Dictionary:
	var equipped := {}
	for member: Dictionary in members.values():
		for instance_id in member["equipment_slots"].values():
			if instance_id != null:
				equipped[instance_id] = true
	return equipped


static func is_compatible(definition: Dictionary, job_id: Variant) -> bool:
	return definition["type"] != "weapon" or job_id in definition["job_ids"]


## The current value is handled by callers before checking availability.
static func equip_reason(slot_id: String, instance_id: Variant, instances: Dictionary,
		catalog: Dictionary, equipped: Dictionary, job_id: Variant) -> Variant:
	if instance_id == null:
		return null
	if not Values.Battle.is_id(instance_id) or not instances.has(instance_id):
		return "equipment_not_owned"
	var definition: Dictionary = catalog["definitions"][instances[instance_id]["definition_id"]]
	if definition["type"] != SLOTS[slot_id]:
		return "wrong_equipment_slot"
	if equipped.has(instance_id):
		return "equipment_in_use"
	if not is_compatible(definition, job_id):
		return "incompatible_equipment"
	return null


static func apply(stats: Dictionary, slots: Dictionary, instances: Dictionary,
		catalog: Dictionary, job_id: Variant) -> Dictionary:
	var adjusted := stats.duplicate()
	for instance_id in slots.values():
		if instance_id == null:
			continue
		var instance: Dictionary = instances[instance_id]
		var definition: Dictionary = catalog["definitions"][instance["definition_id"]]
		if not is_compatible(definition, job_id):
			continue
		for stat in definition["base_modifiers"]:
			adjusted[stat] += definition["base_modifiers"][stat]
		for affix: Dictionary in instance["affixes"]:
			var stat: String = catalog["affixes"][affix["id"]]["stat"]
			adjusted[stat] += affix["value"]
	for stat in adjusted:
		adjusted[stat] = clampi(adjusted[stat], 0, Values.MAX_AMOUNT)
	return adjusted
