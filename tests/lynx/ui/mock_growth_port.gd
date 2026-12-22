extends RefCounted
## Fixed GrowthView responses for the 004A demo. Jobs, stats and outcomes are fixture data.

const ROWAN := "p_rowan"
const MIRA := "p_mira"
const CINDER := "lynx_rowan"
const DEW := "lynx_mira"
const SPARE := "lynx_cinder_spare"
const FLINT := "lynx_flint"
const EQUIPMENT := {"equipment_id": "heat_band", "label": "耐熱バンド（試作）"}
const PROFILES := {
	CINDER: ["Cinder", "先導士", 0, 12, 48, 10, 33, 15, 14, 10, 19],
	DEW: ["Dew", "修復士", 1, 22, 35, 20, 15, 10, 30, 15, 12],
	SPARE: ["Cinder (spare)", "先導士", 1, 45, 48, 10, 33, 15, 14, 10, 19],
	FLINT: ["Flint", "鎮護士", 0, 0, 51, 10, 28, 20, 12, 10, 14],
}
const EVOLVED_PROFILE := ["Cinder", "炎護士", 2, 45, 53, 12, 36, 17, 16, 12, 19]
const ART_LABELS := {"mend": "手当て", "pulse": "波動", "ember": "火花", "focus": "集中"}

var editable := true
var view_id := "mock-growth"
var revision := 5
var submit_calls := 0
var calls: Array[Dictionary] = []
var _slots := [ROWAN, null, null, null]
var _links := {ROWAN: CINDER, MIRA: DEW}
var _wanted := {ROWAN: ["mend", "pulse"], MIRA: []}
var _evolved: Variant = null


func get_view() -> Dictionary:
	var lynxes: Array[Dictionary] = []
	var choices: Array[Dictionary] = []
	for id: String in PROFILES:
		var profile := _profile(id)
		var owner: Variant = _links.find_key(id)
		lynxes.append({"lynx_instance_id": id, "species_name": profile[0], "stage": profile[2],
			"learning": profile[3], "next_stage_learning": null if id in [FLINT, _evolved] else (45 if id in [DEW, SPARE] else 20),
			"linked_unit_id": owner, "evolution_id": "evolve_flare_guard" if id == _evolved else null})
		if id == CINDER or id == SPARE:
			var reason: Variant = null
			if id == _evolved:
				reason = "already_evolved"
			elif _evolved != null:
				reason = "insufficient_materials"
			elif id == CINDER:
				reason = "insufficient_learning"
			choices.append(_choice("evolve_" + id, "evolve", "Evolve into Flare Guard", reason,
				null, id, null, "evolve_flare_guard", null, {"warden_core": 1}))
		for unit: String in [ROWAN, MIRA]:
			if owner == unit:
				continue
			var kind := "change_link" if owner == null else "swap_link"
			choices.append(_choice("link_" + unit + "_" + id, kind, "Link with " + profile[0],
				null, unit, id, owner))
	for index in _slots.size():
		if _slots[index] != null:
			var reason: Variant = "last_active_member" if _slots.count(null) == 3 else null
			choices.append(_choice("clear_%d" % index, "clear_slot", "Clear slot", reason,
				null, null, null, null, index))
		for unit: String in [ROWAN, MIRA]:
			if unit not in _slots:
				choices.append(_choice("slot_%s_%d" % [unit, index], "set_slot",
					"Place " + _name(unit), null, unit, null, null, null, index))
	return {"version": 1, "view_id": view_id, "revision": revision, "editable": editable,
		"members": [_member(ROWAN), _member(MIRA)], "lynxes": lynxes, "slots": _slots.duplicate(),
		"choices": choices}


func submit(command: Dictionary) -> Dictionary:
	submit_calls += 1
	calls.append(command.duplicate(true))
	if command["view_id"] != view_id:
		return _reply("stale_view")
	if command["revision"] != revision:
		return _reply("stale_revision")
	if not editable:
		return _reply("battle_active")
	if command["action"] == "set_inherited":
		var unit: String = command["unit_id"]
		var wanted: Array = command["inherited_art_ids"]
		if unit not in _wanted or not [[], ["pulse"], ["mend"], ["mend", "pulse"], ["pulse", "mend"]].has(wanted):
			return _reply("invalid_growth_command")
		if _wanted[unit] != wanted:
			_wanted[unit] = wanted.duplicate()
			revision += 1
		return _reply()
	for choice: Dictionary in get_view()["choices"]:
		if choice["option_id"] != command["option_id"]:
			continue
		if not choice["enabled"]:
			return _reply(choice["reason"])
		var unit: Variant = choice["unit_id"]
		var lynx: Variant = choice["lynx_instance_id"]
		match choice["kind"]:
			"swap_link":
				_links[choice["other_unit_id"]] = _links[unit]
				_links[unit] = lynx
			"change_link":
				_links[unit] = lynx
			"evolve":
				_evolved = lynx
			"set_slot":
				_slots[choice["slot_index"]] = unit
			"clear_slot":
				_slots[choice["slot_index"]] = null
		revision += 1
		return _reply()
	return _reply("invalid_growth_command")


func _member(id: String) -> Dictionary:
	var lynx: String = _links[id]
	var p := _profile(lynx)
	var rowan := id == ROWAN
	var syncs := {ROWAN: {CINDER: 42, SPARE: 19}, MIRA: {DEW: 96}}
	var wanted: Array = _wanted[id]
	var art_ids: Array = wanted.duplicate()
	for art: String in ART_LABELS:
		if art not in art_ids:
			art_ids.append(art)
	# Fixed response rows for this fixture's jobs and the two learned arts.
	var reasons := {"mend": null, "pulse": null, "ember": "not_learned", "focus": "not_inheritable"}
	var usage_by_order := {"": 0, "mend": 2, "pulse": 2, "mend,pulse": 2, "pulse,mend": 2}
	var capacity := 2
	match p[1]:
		"修復士":
			capacity = 4
			reasons["mend"] = "native_art"
			reasons["pulse"] = "native_art"
			usage_by_order = {"": 0, "mend": 0, "pulse": 0, "mend,pulse": 0, "pulse,mend": 0}
		"鎮護士":
			reasons["mend"] = "incompatible"
			reasons["pulse"] = "native_art"
			usage_by_order = {"": 0, "mend": 0, "pulse": 0, "mend,pulse": 0, "pulse,mend": 0}
		"炎護士":
			capacity = 6
			reasons["mend"] = "native_art"
			usage_by_order = {"": 0, "mend": 0, "pulse": 2, "mend,pulse": 2, "pulse,mend": 2}
		_:
			if lynx == SPARE:
				capacity = 4
				usage_by_order = {"": 0, "mend": 2, "pulse": 2, "mend,pulse": 4, "pulse,mend": 4}
			elif wanted.size() == 2:
				reasons[wanted[1]] = "over_capacity"
	var arts: Array[Dictionary] = []
	for art: String in art_ids:
		var learned := rowan and art in ["mend", "pulse"]
		var configured := art in wanted
		var reason: Variant = reasons[art] if learned or art == "focus" else "not_learned"
		arts.append({"art_id": art, "label": ART_LABELS[art], "learned": learned,
			"progress": null if art == "focus" else (2 if learned else (1 if art == "ember" and rowan else 0)),
			"required": null if art == "focus" else 2,
			"origin": "native" if reason == "native_art" else ("inherited" if configured else "protocol"),
			"capacity_cost": null if art == "focus" else 2, "configured": configured,
			"enabled": (configured and reason == null) or reason == "native_art", "reason": reason})
	var equipment: Array[Dictionary] = []
	if rowan:
		# 004A equipment-compatibility.json swaps Vanguard → Mender → Vanguard.
		var compatibility := EQUIPMENT.duplicate()
		compatibility["enabled"] = lynx in [CINDER, SPARE]
		compatibility["reason"] = null if compatibility["enabled"] else "incompatible_equipment"
		equipment.append(compatibility)
	return {"unit_id": id, "name": _name(id), "level": 2 if rowan else 1, "exp": 18 if rowan else 2,
		"next_level_exp": 40 if rowan else 16, "hp": (35 if lynx == DEW else 44) if rowan else 32,
		"ap": 10 if rowan or lynx != DEW else 16,
		"stats": {"max_hp": p[4], "max_ap": p[5], "physical_attack": p[6], "physical_defense": p[7],
			"art_power": p[8], "art_resistance": p[9], "speed": p[10]},
		"lynx_instance_id": lynx, "job_name": p[1], "sync": syncs[id].get(lynx, 0),
		"link_gauge": 52 if rowan else 12, "link_gauge_max": 100, "capacity_max": capacity,
		"capacity_used": usage_by_order[",".join(wanted)], "arts": arts, "equipment": equipment}


func _profile(id: String) -> Array:
	return EVOLVED_PROFILE if id == _evolved else PROFILES[id]


func _name(id: String) -> String:
	return "Rowan" if id == ROWAN else "Mira"


func _choice(id: String, kind: String, label: String, reason: Variant = null, unit: Variant = null,
		lynx: Variant = null, other: Variant = null, evolution: Variant = null,
		slot: Variant = null, materials: Dictionary = {}) -> Dictionary:
	return {"option_id": id, "kind": kind, "label": label, "enabled": reason == null,
		"reason": reason, "unit_id": unit, "lynx_instance_id": lynx, "other_unit_id": other,
		"evolution_id": evolution, "slot_index": slot, "material_cost": materials}


func _reply(code := "") -> Dictionary:
	return {"ok": code.is_empty(), "view": get_view(),
		"error": null if code.is_empty() else {"code": code, "message": code, "path": null}}
