extends "res://src/data/lynx/value_reader.gd"

const Rules := preload("res://src/domain/lynx/growth_rules.gd")
const EquipmentView := preload("res://src/domain/lynx/equipment_view.gd")
const Loadout := preload("res://src/domain/equipment/loadout.gd")
const COMMAND_FIELDS := ["view_id", "revision", "action"]
const LEGACY_FIELDS := ["option_id", "unit_id", "inherited_art_ids"]
const EQUIPMENT_FIELDS := ["unit_id", "slot_id", "instance_id"]


static func evaluate_equipment(equipment_ids: Variant, job_id: Variant, growth: Variant) -> Dictionary:
	var reader := new("invalid_catalog")
	if (not reader.fields(growth, ["version", "jobs", "equipment_compatibility"], "growth")
			or not reader.version(growth["version"], "growth.version")
			or not reader.fields(growth["jobs"], [], "jobs")
			or not reader.fields(growth["equipment_compatibility"], [], "equipment_compatibility")):
		return {"equipment": null, "error": reader.problem}
	reader.code = "invalid_state"
	if (not reader.ids(equipment_ids, "equipment_ids", growth["equipment_compatibility"])
			or (job_id != null and not reader.known_id(job_id, growth["jobs"], "job_id"))):
		return {"equipment": null, "error": reader.problem}
	reader.code = "invalid_catalog"
	if not reader._equipment_definitions(equipment_ids, job_id, growth):
		return {"equipment": null, "error": reader.problem}
	return {"equipment": _equipment(equipment_ids, job_id, growth), "error": null}


func _equipment_definitions(equipment_ids: Array, job_id: Variant, growth: Dictionary) -> bool:
	if job_id != null:
		var job: Variant = growth["jobs"][job_id]
		if not fields(job, ["capabilities"], "job") or not ids(job["capabilities"], "job.capabilities"):
			return false
	for item_id in equipment_ids:
		var item: Variant = growth["equipment_compatibility"][item_id]
		var path: String = "equipment_compatibility." + item_id
		if (not fields(item, ["label", "required_capabilities"], path)
				or not ids(item["required_capabilities"], path + ".required_capabilities")):
			return false
		if not item["label"] is String:
			return fail(path + ".label", "Expected an equipment label.")
	return true


static func _equipment(equipment_ids: Array, job_id: Variant, growth: Dictionary) -> Array:
	var capabilities: Array = [] if job_id == null else growth["jobs"][job_id]["capabilities"]
	var equipment := []
	for item_id in equipment_ids:
		var definition: Dictionary = growth["equipment_compatibility"][item_id]
		var enabled := Rules.has_capabilities(capabilities, definition["required_capabilities"])
		equipment.append({
			"equipment_id": item_id, "label": definition["label"], "enabled": enabled,
			"reason": null if enabled else "incompatible_equipment",
		})
	return equipment


static func build_view(state: Dictionary, growth: Dictionary, battle: Dictionary, view_id: Variant, editable: Variant) -> Dictionary:
	var reader := new("invalid_growth_command")
	if not reader.id(view_id, "view_id"):
		return {"view": null, "error": reader.problem}
	if not editable is bool:
		return {"view": null, "error": Battle.error("invalid_growth_command", "Expected an editability flag.", "editable")}
	var members := []
	for unit_id in state["roster"]:
		members.append(_member_view(unit_id, state, growth, battle))
	var other_ids: Array = state["members"].keys().filter(func(unit_id: String) -> bool: return unit_id not in state["roster"])
	other_ids.sort()
	for unit_id in other_ids:
		members.append(_member_view(unit_id, state, growth, battle))

	var owners := _owners(state["links"])
	var owned_ids: Array = state["owned_lynxes"].keys()
	owned_ids.sort()
	var lynxes := []
	for instance_id in owned_ids:
		var instance: Dictionary = state["owned_lynxes"][instance_id]
		var index := Rules.stage(instance, growth)
		var next_learning: Variant = null
		if index + 1 < growth["stages"].size():
			next_learning = growth["stages"][index + 1]["min_learning"]
		lynxes.append({
			"lynx_instance_id": instance_id, "species_name": growth["species"][instance["species_id"]]["name"],
			"learning": instance["learning"], "stage": index, "next_stage_learning": next_learning,
			"linked_unit_id": owners.get(instance_id), "evolution_id": instance["evolution_id"],
		})
	var view := {
		"version": state["version"], "view_id": view_id, "revision": state["revision"], "editable": editable,
		"members": members, "lynxes": lynxes, "slots": state["active_slots"].duplicate(),
		"choices": _choices(state, growth, battle, editable),
	}
	if state["version"] == 2:
		view["equipment"] = EquipmentView.build(state, growth, battle, editable)
	return {"view": view, "error": null}


static func _member_view(unit_id: String, state: Dictionary, growth: Dictionary, battle: Dictionary) -> Dictionary:
	var member: Dictionary = state["members"][unit_id]
	var facts := Rules.member_facts(unit_id, state, growth, battle)
	var job_id: Variant = facts["job_id"]
	var job: Dictionary = growth["jobs"].get(job_id, {})
	var native := []
	if job_id != null:
		native = Rules.native_arts(job, Rules.stage(state["owned_lynxes"][facts["instance_id"]], growth))
	var inherited := Rules.inheritance(member, job, native, facts["capacity"], growth)
	var thresholds: Array = growth["characters"][member["character_id"]]["level_exp"]
	var next_exp: Variant = thresholds[facts["level"]] if facts["level"] < thresholds.size() else null
	return {
		"unit_id": unit_id, "name": battle["characters"][member["character_id"]]["name"], "level": facts["level"],
		"exp": member["exp"], "next_level_exp": next_exp, "hp": member["hp"], "ap": member["ap"], "stats": facts["stats"],
		"lynx_instance_id": facts["instance_id"], "job_name": job.get("name"), "sync": facts["sync"],
		"link_gauge": member["link_gauge"], "link_gauge_max": growth["link_gauge_max"],
		"capacity_used": inherited["used"], "capacity_max": facts["capacity"],
		"arts": _art_views(member, job, native, inherited, growth, battle["arts"], facts["capacity"]),
		"equipment": [] if state["version"] == 2 else _equipment(member["equipment_ids"], job_id, growth),
	}


static func _art_views(member: Dictionary, job: Dictionary, native: Array, inherited: Dictionary,
		growth: Dictionary, arts: Dictionary, capacity: int) -> Array:
	var protocol_ids: Array = growth["protocols"].keys()
	protocol_ids.sort()
	var configured_ids: Array = member["inherited_art_ids"]
	var order := native.filter(func(art_id: String) -> bool: return art_id not in configured_ids) + configured_ids
	for art_id in protocol_ids:
		if art_id not in order:
			order.append(art_id)

	var views := []
	for art_id in order:
		var is_native: bool = art_id in native
		var configured: bool = art_id in configured_ids
		var protocol: Dictionary = growth["protocols"].get(art_id, {})
		var learned: bool = art_id in member["learned_art_ids"]
		var reason: Variant = inherited["reasons"].get(art_id)
		var origin := "native" if is_native else ("inherited" if configured else "protocol")
		if not configured and not is_native:
			if not learned:
				reason = "not_learned"
			elif job.is_empty() or not Rules.has_capabilities(job["capabilities"], protocol["required_capabilities"]):
				reason = "incompatible"
			elif protocol["capacity_cost"] > capacity - inherited["used"]:
				reason = "over_capacity"
		views.append({
			"art_id": art_id, "label": arts[art_id]["name"], "learned": learned,
			"progress": null if protocol.is_empty() else member["protocol_wins"].get(art_id, 0),
			"required": protocol.get("victories_required"), "origin": origin, "capacity_cost": protocol.get("capacity_cost"),
			"configured": configured, "enabled": reason == null and (is_native or configured), "reason": reason,
		})
	return views


static func _owners(links: Dictionary) -> Dictionary:
	var owners := {}
	for unit_id in links:
		owners[links[unit_id]] = unit_id
	return owners


static func _choice(kind: String, label: String, editable: bool, targets: Dictionary, reason: Variant = null) -> Dictionary:
	var option := {
		"kind": kind, "label": label, "unit_id": null, "lynx_instance_id": null,
		"other_unit_id": null, "evolution_id": null, "slot_index": null, "material_cost": {},
	}
	option.merge(targets, true)
	option["option_id"] = JSON.stringify([
		kind, option["unit_id"], option["lynx_instance_id"], option["other_unit_id"], option["evolution_id"], option["slot_index"],
	])
	option["reason"] = reason if editable else "battle_active"
	option["enabled"] = option["reason"] == null
	return option


static func _choices(state: Dictionary, growth: Dictionary, battle: Dictionary, editable: bool) -> Array:
	var choices := []
	var owners := _owners(state["links"])
	var owned_ids: Array = state["owned_lynxes"].keys()
	owned_ids.sort()
	var unit_ids: Array = state["members"].keys()
	unit_ids.sort()
	for unit_id in unit_ids:
		var name: String = battle["characters"][state["members"][unit_id]["character_id"]]["name"]
		for instance_id in owned_ids:
			var other: Variant = owners.get(instance_id)
			var instance: Dictionary = state["owned_lynxes"][instance_id]
			var species_name: String = growth["species"][instance["species_id"]]["name"]
			if other == null or other == unit_id:
				choices.append(_choice("change_link", "%s → %s" % [name, species_name], editable,
					{"unit_id": unit_id, "lynx_instance_id": instance_id}))
			else:
				var other_name: String = battle["characters"][state["members"][other]["character_id"]]["name"]
				var reason: Variant = null if state["links"].has(unit_id) else "no_link_to_swap"
				choices.append(_choice("swap_link", "%s ↔ %s" % [name, other_name], editable,
					{"unit_id": unit_id, "lynx_instance_id": instance_id, "other_unit_id": other}, reason))

	var evolution_ids: Array = growth["evolutions"].keys()
	evolution_ids.sort()
	for instance_id in owned_ids:
		var instance: Dictionary = state["owned_lynxes"][instance_id]
		for evolution_id in evolution_ids:
			var evolution: Dictionary = growth["evolutions"][evolution_id]
			if evolution["species_id"] != instance["species_id"]:
				continue
			var name: String = growth["jobs"][evolution["job_id"]]["name"]
			choices.append(_choice("evolve", name, editable, {
				"lynx_instance_id": instance_id, "evolution_id": evolution_id, "material_cost": evolution["material_cost"].duplicate(),
			}, _evolution_reason(instance, evolution, state["materials"])))

	var slots: Array = state["active_slots"]
	for index in range(slots.size()):
		choices.append(_choice("clear_slot", "枠%dを空ける" % (index + 1), editable, {"slot_index": index}))
		for unit_id in state["roster"]:
			var name: String = battle["characters"][state["members"][unit_id]["character_id"]]["name"]
			var reason: Variant = "already_in_slot" if unit_id in slots and slots[index] != unit_id else null
			choices.append(_choice("set_slot", "枠%d：%s" % [index + 1, name], editable,
				{"slot_index": index, "unit_id": unit_id}, reason))
	return choices


static func _evolution_reason(instance: Dictionary, evolution: Dictionary, materials: Dictionary) -> Variant:
	if instance["evolution_id"] != null:
		return "already_evolved"
	if instance["learning"] < evolution["min_learning"]:
		return "insufficient_learning"
	for material_id in evolution["material_cost"]:
		if materials.get(material_id, 0) < evolution["material_cost"][material_id]:
			return "insufficient_materials"
	return null


static func prepare(state: Dictionary, growth: Dictionary, battle: Dictionary, view: Variant, command: Variant) -> Dictionary:
	var reader := new("invalid_growth_command")
	if not reader._check_edit(state, view, command):
		return {"state": null, "error": reader.problem}
	var changed := false
	match command["action"]:
		"set_inherited":
			changed = reader._set_inherited(state, command, growth)
		"set_equipment":
			changed = reader._set_equipment(state, command, growth)
		"choose":
			changed = reader._choose(state, command["option_id"], growth, battle)
	if reader.problem == null and changed:
		if (reader.integer(state["revision"] + 1, "revision")
				and Rules.cap_vitals(state, growth, battle, reader)):
			state["revision"] += 1
	return {"state": state if reader.problem == null else null, "error": reader.problem}


func _check_edit(state: Dictionary, view: Variant, command: Variant) -> bool:
	if (not fields(view, ["version", "view_id", "revision", "editable"], "view")
			or not integer(view["version"], "view.version", 1, 2)
			or not id(view["view_id"], "view.view_id") or not integer(view["revision"], "view.revision")
			or not fields(command, COMMAND_FIELDS, "command") or not id(command["view_id"], "command.view_id")
			or not integer(command["revision"], "command.revision")):
		return false
	if not view["editable"] is bool:
		return fail("view.editable", "Expected an editability flag.")
	if view["version"] != state["version"] or view["view_id"] != command["view_id"]:
		code = "stale_view"
		return fail("view", "The command does not address the current growth view.")
	if view["revision"] != command["revision"] or view["revision"] != state["revision"]:
		if state["version"] == 1:
			code = "stale_view"
			return fail("view", "The command does not address the current growth view.")
		code = "stale_revision"
		return fail("command.revision", "The growth state has changed.")
	if not view["editable"]:
		code = "battle_active"
		return fail("view.editable", "Growth edits are locked.")
	if command["action"] == "set_equipment":
		if state["version"] != 2:
			return fail("command.action", "Equipment edits need a version 2 growth view.")
		return fields(command, EQUIPMENT_FIELDS, "command")
	if not fields(command, LEGACY_FIELDS, "command"):
		return false
	match command["action"]:
		"choose":
			if (not id(command["option_id"], "command.option_id") or command["unit_id"] != null
					or command["inherited_art_ids"] != []):
				return fail("command", "Choose expects an option ID with no unit or inherited arts.")
		"set_inherited":
			if command["option_id"] != null or not known_id(command["unit_id"], state["members"], "command.unit_id"):
				return fail("command", "Set inherited expects a unit ID with no option.")
		_:
			return fail("command.action", "Unknown growth action.")
	return true


func _set_equipment(state: Dictionary, command: Dictionary, growth: Dictionary) -> bool:
	var unit_id: Variant = command["unit_id"]
	var slot_id: Variant = command["slot_id"]
	if not Battle.is_id(unit_id) or not state["members"].has(unit_id):
		return fail("command.unit_id", "Unknown party member.")
	if not slot_id is String or not Loadout.SLOTS.has(slot_id):
		code = "invalid_equipment_slot"
		return fail("command.slot_id", "Unknown equipment slot.")
	var slots: Dictionary = state["members"][unit_id]["equipment_slots"]
	var instance_id: Variant = command["instance_id"]
	if slots[slot_id] == instance_id:
		return false
	var lynx_id: Variant = state["links"].get(unit_id)
	var job: Variant = null if lynx_id == null else Rules.job_id(state["owned_lynxes"][lynx_id], growth)
	var reason: Variant = Loadout.equip_reason(slot_id, instance_id, state["equipment_instances"],
		growth["equipment"], Loadout.equipped_ids(state["members"]), job)
	if reason != null:
		code = reason
		return fail("command.instance_id", "Equipment cannot be placed in this slot: %s." % reason)
	slots[slot_id] = instance_id
	return true


func _set_inherited(state: Dictionary, command: Dictionary, growth: Dictionary) -> bool:
	var member: Dictionary = state["members"][command["unit_id"]]
	var desired: Variant = command["inherited_art_ids"]
	if not ids(desired, "command.inherited_art_ids", growth["protocols"]):
		return false
	for art_id in desired:
		if art_id not in member["learned_art_ids"]:
			return fail("command.inherited_art_ids", "Only learned inheritable arts can be configured.")
	if member["inherited_art_ids"] == desired:
		return false
	member["inherited_art_ids"] = desired.duplicate()
	return true


func _choose(state: Dictionary, option_id: String, growth: Dictionary, battle: Dictionary) -> bool:
	for choice: Dictionary in _choices(state, growth, battle, true):
		if choice["option_id"] == option_id:
			if not choice["enabled"]:
				code = "insufficient_materials" if choice["reason"] == "insufficient_materials" else "growth_option_disabled"
				return fail("command.option_id", "Growth choice is unavailable: %s." % choice["reason"])
			return _apply_choice(state, choice)
	return fail("command.option_id", "Unknown growth choice.")


func _apply_choice(state: Dictionary, choice: Dictionary) -> bool:
	var unit_id: Variant = choice["unit_id"]
	var instance_id: Variant = choice["lynx_instance_id"]
	match choice["kind"]:
		"change_link":
			if state["links"].get(unit_id) == instance_id:
				return false
			state["links"][unit_id] = instance_id
		"swap_link":
			state["links"][choice["other_unit_id"]] = state["links"][unit_id]
			state["links"][unit_id] = instance_id
		"evolve":
			state["owned_lynxes"][instance_id]["evolution_id"] = choice["evolution_id"]
			for material_id in choice["material_cost"]:
				state["materials"][material_id] -= choice["material_cost"][material_id]
		"set_slot", "clear_slot":
			var index: int = choice["slot_index"]
			if state["active_slots"][index] == unit_id:
				return false
			state["active_slots"][index] = unit_id
	return true
