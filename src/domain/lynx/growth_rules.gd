extends RefCounted

const Values := preload("res://src/data/lynx/value_reader.gd")
const Battle := preload("res://src/data/battle/battle_validation.gd")
const Loadout := preload("res://src/domain/equipment/loadout.gd")
const MAX_AMOUNT := Values.MAX_AMOUNT


static func threshold_index(amount: int, thresholds: Array) -> int:
	return thresholds.bsearch(amount, false) - 1


static func stage(instance: Dictionary, growth: Dictionary) -> int:
	var selection: Variant = instance["evolution_id"]
	if selection != null:
		return growth["evolutions"][selection]["stage"]

	var automatic_max: int = growth["stages"].size() - 1
	for evolution: Dictionary in growth["evolutions"].values():
		if evolution["species_id"] == instance["species_id"]:
			automatic_max = mini(automatic_max, evolution["stage"] - 1)
	var stages: Array = growth["stages"]
	var index := automatic_max
	while stages[index]["min_learning"] > instance["learning"]:
		index -= 1
	return index


static func job_id(instance: Dictionary, growth: Dictionary) -> String:
	if instance["evolution_id"] != null:
		return growth["evolutions"][instance["evolution_id"]]["job_id"]
	return growth["species"][instance["species_id"]]["base_job_id"]


static func member_facts(unit_id: String, state: Dictionary, growth: Dictionary, battle: Dictionary,
		equipment_slots: Variant = null) -> Dictionary:
	var member: Dictionary = state["members"][unit_id]
	var definition: Dictionary = growth["characters"][member["character_id"]]
	var base: Dictionary = battle["characters"][member["character_id"]]
	var level_index := threshold_index(member["exp"], definition["level_exp"])
	var instance_id: Variant = state["links"].get(unit_id)
	var instance: Dictionary = state["owned_lynxes"].get(instance_id, {})
	var index := stage(instance, growth) if instance_id != null else 0
	var job: Variant = job_id(instance, growth) if instance_id != null else null
	var modifiers: Dictionary = {}
	if instance_id != null:
		modifiers = growth["species"][instance["species_id"]]["stage_modifiers"][index]

	var stats := {}
	for stat in Battle.STATS:
		var value: Variant = _stat(
			base["stats"][stat] + modifiers.get(stat, 0),
			definition["growth_per_level"].get(stat, 0), level_index, 1 if stat == "max_hp" else 0
		)
		if value == null:
			return {}
		stats[stat] = value

	if state["version"] == 2:
		var slots: Dictionary = member["equipment_slots"] if equipment_slots == null else equipment_slots
		stats = Loadout.apply(stats, slots, state["equipment_instances"], growth["equipment"], job)

	var strength: int = base["strength"] + 2 * level_index + index
	if strength > MAX_AMOUNT:
		return {}
	return {
		"stats": stats, "level": level_index + 1, "strength": strength, "job_id": job,
		"instance_id": instance_id, "capacity": growth["stages"][index]["inherit_capacity"] if job != null else 0,
		"sync": state["sync"].get(unit_id, {}).get(instance_id, 0) if job != null else null,
	}


## Check the product against its remaining range before multiplying. Even with the largest
## allowed base and modifier, their sum and the differences below fit in a signed 64-bit int.
static func _stat(base: int, delta: int, steps: int, minimum: int) -> Variant:
	if delta > 0:
		@warning_ignore("integer_division")
		if base > MAX_AMOUNT or steps > (MAX_AMOUNT - base) / delta:
			return null
	elif delta < 0:
		if base <= minimum:
			return minimum
		@warning_ignore("integer_division")
		if steps > (base - minimum) / -delta:
			return minimum
	var total := maxi(minimum, base + steps * delta)
	return total if total <= MAX_AMOUNT else null


static func native_arts(job: Dictionary, index: int) -> Array:
	var unlocked := []
	for art_id in job["native_art_ids"]:
		if job["native_art_min_stage"][art_id] <= index:
			unlocked.append(art_id)
	return unlocked


static func has_capabilities(capabilities: Array, required: Array) -> bool:
	for capability in required:
		if capability not in capabilities:
			return false
	return true


static func inheritance(member: Dictionary, job: Dictionary, native: Array, capacity: int, growth: Dictionary) -> Dictionary:
	var reasons := {}
	var enabled := []
	var used := 0
	for art_id in member["inherited_art_ids"]:
		var protocol: Dictionary = growth["protocols"][art_id]
		var cost: int = protocol["capacity_cost"]
		var reason: Variant = null
		if art_id in native:
			reason = "native_art"
		elif job.is_empty() or not has_capabilities(job["capabilities"], protocol["required_capabilities"]):
			reason = "incompatible"
		elif cost > capacity - used:
			reason = "over_capacity"
		else:
			enabled.append(art_id)
			used += cost
		reasons[art_id] = reason
	return {"enabled": enabled, "reasons": reasons, "used": used}


## A change is committed as a whole by the caller. This helper only edits its detached candidate.
static func cap_vitals(state: Dictionary, growth: Dictionary, battle: Dictionary, reader: Values,
		replenish: bool = false) -> bool:
	for unit_id in state["members"]:
		var facts := member_facts(unit_id, state, growth, battle)
		if facts.is_empty():
			return reader.fail("members." + unit_id, "Derived stats or strength exceed the supported integer range.")
		var member: Dictionary = state["members"][unit_id]
		var stats: Dictionary = facts["stats"]
		member["hp"] = stats["max_hp"] if replenish else mini(member["hp"], stats["max_hp"])
		member["ap"] = stats["max_ap"] if replenish else mini(member["ap"], stats["max_ap"])
	return true
