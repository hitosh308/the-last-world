extends SceneTree

const Domain := preload("res://src/domain/lynx/growth_domain.gd")
const GrowthCatalog := preload("res://src/data/lynx/growth_catalog.gd")
const BattleCatalog := preload("res://src/data/battle/battle_catalog.gd")
const Validation := preload("res://src/data/battle/battle_validation.gd")
const BattleSession := preload("res://src/domain/battle/battle_session.gd")
const SAMPLES := "res://docs/lynx/proto-004a/samples/"
const MAX_AMOUNT := 9007199254740991
const ROWAN := "p_rowan"
const MIRA := "p_mira"
const CINDER := "lynx_rowan"
const DEW := "lynx_mira"
const SPARE := "lynx_cinder_spare"
const FLINT := "lynx_flint"

var _growth: Dictionary
var _battle: Dictionary
var _progression: Dictionary
var _flow: Dictionary
var _case: String
var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var battle := BattleCatalog.load_catalog()
	if battle["error"] != null:
		printerr(battle["error"])
		quit(1)
		return
	_battle = battle["catalog"]
	var growth := GrowthCatalog.load_catalog(_battle)
	if growth["error"] != null:
		printerr(growth["error"])
		quit(1)
		return
	_growth = growth["catalog"]
	_progression = _json(SAMPLES + "progression.json")
	_flow = _json(SAMPLES + "battle-flow.json")
	var cases := [_b01, _b02, _b03, _b04, _b05, _b06, _b07, _b08]
	for index in range(cases.size()):
		_case = "B%02d" % (index + 1)
		var first := _checks
		var failed := _failures
		if cases[index].call() != true:
			_check(false, "case did not finish")
		print("%s: %d checks, %d failures" % [_case, _checks - first, _failures - failed])
	_case = "FIX01"
	var first := _checks
	var failed := _failures
	if not _inherited_view_order():
		_check(false, "case did not finish")
	print("%s: %d checks, %d failures" % [_case, _checks - first, _failures - failed])
	print("PROTO-004B: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		printerr("%s: %s" % [_case, label])


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	_check(_equivalent(actual, expected), "%s; expected %s, got %s" % [label, str(expected), str(actual)])


## Design fixtures are JSON, where Godot parses integer-valued numbers as floats.
func _equivalent(actual: Variant, expected: Variant) -> bool:
	if actual is Dictionary and expected is Dictionary:
		if actual.size() != expected.size() or not actual.has_all(expected.keys()):
			return false
		for key in actual:
			if not _equivalent(actual[key], expected[key]):
				return false
		return true
	if actual is Array and expected is Array:
		if actual.size() != expected.size():
			return false
		for index in range(actual.size()):
			if not _equivalent(actual[index], expected[index]):
				return false
		return true
	return actual == expected


func _json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _state() -> Dictionary:
	return _progression.duplicate(true)


func _view(state: Dictionary, growth: Dictionary = {}, editable: bool = true) -> Dictionary:
	if growth.is_empty():
		growth = _growth
	var reply := Domain.build_growth_view(state, growth, _battle, "screen-1", editable)
	_equal(reply["error"], null, "growth view")
	return reply["view"] if reply["view"] != null else {}


func _row(rows: Array, key: String, value: Variant) -> Dictionary:
	for row: Dictionary in rows:
		if row[key] == value:
			return row
	return {}


func _choice(view: Dictionary, match_fields: Dictionary) -> Dictionary:
	for choice: Dictionary in view["choices"]:
		var matches := true
		for key in match_fields:
			if choice[key] != match_fields[key]:
				matches = false
				break
		if matches:
			return choice
	_check(false, "missing choice %s" % str(match_fields))
	return {}


func _choose(view: Dictionary, fields: Dictionary) -> Dictionary:
	return {
		"view_id": view["view_id"], "revision": view["revision"], "action": "choose",
		"option_id": _choice(view, fields).get("option_id"), "unit_id": null, "inherited_art_ids": [],
	}


func _set_inherited(view: Dictionary, unit_id: String, arts: Array) -> Dictionary:
	return {
		"view_id": view["view_id"], "revision": view["revision"], "action": "set_inherited",
		"option_id": null, "unit_id": unit_id, "inherited_art_ids": arts,
	}


func _edit(state: Dictionary, fields: Dictionary, growth: Dictionary = {}) -> Dictionary:
	if growth.is_empty():
		growth = _growth
	var view := _view(state, growth)
	var reply := Domain.prepare_growth_change(state, growth, _battle, view, _choose(view, fields))
	_equal(reply["error"], null, "successful edit %s" % str(fields))
	return reply["state"] if reply["state"] != null else state


func _reject(reply: Dictionary, code: String, label: String, value_key: String = "state") -> void:
	_equal(reply.get(value_key), null, label + " has no candidate")
	var error: Variant = reply.get("error")
	_check(error is Dictionary and error.get("code") == code and error.has_all(["message", "path"]),
		"%s expected error %s, got %s" % [label, code, str(error)])


func _snapshot(state: Dictionary, growth: Dictionary = {}) -> Dictionary:
	if growth.is_empty():
		growth = _growth
	var profiles := Domain.build_profiles(state, growth, _battle)
	_equal(profiles["error"], null, "prepare profiles for start")
	if profiles["error"] != null:
		return {}
	var start: Dictionary = _flow["start"].duplicate(true)
	start["party"] = []
	start["active_slots"] = state["active_slots"].duplicate()
	start["inventory"] = state["inventory"].duplicate()
	start["strength_overrides"] = profiles["strength_overrides"]
	var pairs := {}
	for unit_id in state["roster"]:
		var member: Dictionary = state["members"][unit_id]
		var instance_id: String = state["links"][unit_id]
		var instance: Dictionary = state["owned_lynxes"][instance_id]
		pairs[unit_id] = instance_id
		start["party"].append({
			"unit_id": unit_id, "character_id": member["character_id"], "lynx_id": instance_id,
			"lynx_name": growth["species"][instance["species_id"]]["name"], "hp": member["hp"], "ap": member["ap"],
		})
	var owned: Array = state["owned_lynxes"].keys()
	owned.sort()
	return {
		"start": start, "context": profiles["context"], "recipients": {
			"revision": state["revision"], "owned_ids": owned, "linked_pairs": pairs,
			"native_art_ids_by_unit": profiles["native_art_ids_by_unit"],
		},
	}


func _victory(party: Dictionary, experienced: Array = [ROWAN]) -> Dictionary:
	var result: Dictionary = _flow["independent_end_examples"]["victory"].duplicate(true)
	result["party_vitals"] = {}
	result["rewards"]["character_exp"] = {}
	result["lynx"]["link_gauge_by_unit"] = {}
	result["inventory"] = party["start"]["inventory"].duplicate()
	for row: Dictionary in party["start"]["party"]:
		var unit_id: String = row["unit_id"]
		result["party_vitals"][unit_id] = {"hp": row["hp"], "ap": row["ap"]}
		result["rewards"]["character_exp"][unit_id] = 28
		result["lynx"]["link_gauge_by_unit"][unit_id] = party["context"]["party_by_unit"][unit_id]["link_gauge"]
	result["lynx"]["experienced_unit_ids"] = experienced
	return result


func _return(state: Dictionary, snapshot: Dictionary, result: Dictionary, growth: Dictionary = {}) -> Dictionary:
	if growth.is_empty():
		growth = _growth
	return Domain.prepare_battle_return(state, growth, _battle, snapshot["start"], snapshot["context"], snapshot["recipients"], result)


func _b01() -> bool:
	var state := _state()
	var checked := Domain.validate_state(state, _growth, _battle)
	_equal(checked["error"], null, "valid progression sample")
	if checked["state"] == null:
		return false
	_equal(Domain.build_profiles(state, _growth, _battle)["context"], _flow["context"], "combat profile matches design")
	_equal(Domain.build_profiles(state, _growth, _battle)["strength_overrides"], _flow["start"]["strength_overrides"], "strength formula")
	var loaded: Dictionary = checked["state"]
	_check(loaded["members"][ROWAN]["exp"] is int, "JSON numbers normalize to integer")
	loaded["members"][ROWAN]["exp"] = 99
	_equal(state, _progression, "validation returns detached state")

	var spare := _edit(state, {"kind": "change_link", "unit_id": ROWAN, "lynx_instance_id": SPARE})
	var original_view := _row(_view(state)["members"], "unit_id", ROWAN)
	var same_stage := _row(_view(spare)["members"], "unit_id", ROWAN)
	_equal(same_stage["stats"], original_view["stats"], "same species and stage stats")
	_equal(same_stage["capacity_max"], original_view["capacity_max"], "same stage capacity")
	_equal(same_stage["sync"], 19, "same species separate pair sync")

	var changed := _edit(state, {"kind": "change_link", "unit_id": ROWAN, "lynx_instance_id": FLINT})
	var context: Dictionary = Domain.build_profiles(changed, _growth, _battle)["context"]["party_by_unit"][ROWAN]
	_equal(context["job_id"], "sentinel", "different species changes job")
	_equal(context["art_ids"], ["pulse"], "different species changes native arts")
	_equal(context["stats"]["physical_defense"], 19, "different species modifiers")
	_equal(context["sync"], 0, "missing pair history defaults to zero")

	for change in ["story_unique", "duplicate_link", "unknown_link", "unknown_sync", "bad_revision", "duplicate_slot", "invalid_hp", "bad_learned"]:
		var invalid := _state()
		match change:
			"story_unique":
				invalid["owned_lynxes"]["flint2"] = invalid["owned_lynxes"][FLINT].duplicate()
			"duplicate_link":
				invalid["links"][MIRA] = CINDER
			"unknown_link":
				invalid["links"][MIRA] = "ghost"
			"unknown_sync":
				invalid["sync"][ROWAN]["ghost"] = 1
			"bad_revision":
				invalid["revision"] = -1
			"duplicate_slot":
				invalid["active_slots"][1] = ROWAN
			"invalid_hp":
				invalid["members"][MIRA]["hp"] = 36
			"bad_learned":
				invalid["members"][MIRA]["learned_art_ids"] = ["pulse"]
		_reject(Domain.validate_state(invalid, _growth, _battle), "invalid_state", change)
		_reject(Domain.build_profiles(invalid, _growth, _battle), "invalid_state", change, "context")
	var invalid := _state()
	invalid["version"] = 2
	_reject(Domain.validate_state(invalid, _growth, _battle), "unsupported_version", "state version")

	for change in ["stage", "numeric", "native_ids", "stage_map", "source", "material", "equipment", "foreign_job"]:
		var growth := _growth.duplicate(true)
		match change:
			"stage":
				growth["stages"][1]["min_learning"] = 0
			"numeric":
				growth["species"]["dew"]["stage_modifiers"][0]["max_ap"] = 9007199254740992.0
			"native_ids":
				growth["jobs"]["mender"]["native_art_ids"].append("ghost")
			"stage_map":
				growth["jobs"]["mender"]["native_art_min_stage"].erase("pulse")
			"source":
				growth["protocols"]["pulse"]["source_species_ids"].append("ghost")
			"material":
				growth["evolutions"]["evolve_flare_guard"]["material_cost"]["warden_core"] = 0
			"equipment":
				growth["equipment_compatibility"]["heat_band"]["required_capabilities"].append("heat")
			"foreign_job":
				growth["species"]["flint"]["base_job_id"] = "ghost"
		_reject(GrowthCatalog.validate(growth, _battle), "invalid_catalog", change, "catalog")
	_equal(GrowthCatalog.validate(_growth, _battle)["catalog"], _json(SAMPLES + "catalog.json")["growth"], "growth catalog mirrors the design sample")
	_reject(GrowthCatalog.load_catalog(_battle, "res://data/lynx/missing.json"), "invalid_catalog", "missing catalog", "catalog")
	return true


func _b02() -> bool:
	var state := _state()
	state["members"][MIRA]["ap"] = 20
	var view := _view(state)
	var before := state.duplicate(true)
	var same := _choose(view, {"kind": "change_link", "unit_id": ROWAN, "lynx_instance_id": CINDER})
	_equal(Domain.prepare_growth_change(state, _growth, _battle, view, same)["state"], state, "same link no-op")

	var swap := _choose(view, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": DEW})
	var unconfirmed := swap.duplicate()
	unconfirmed["option_id"] = String(swap["option_id"]).replace("swap_link", "change_link")
	_reject(Domain.prepare_growth_change(state, _growth, _battle, view, unconfirmed), "invalid_growth_command", "unconfirmed steal")
	var forged := view.duplicate(true)
	forged["choices"].append({"option_id": unconfirmed["option_id"], "enabled": true})
	_reject(Domain.prepare_growth_change(state, _growth, _battle, forged, unconfirmed), "invalid_growth_command", "client supplied choices ignored")
	var readonly := _view(state, _growth, false)
	_reject(Domain.prepare_growth_change(state, _growth, _battle, readonly, swap), "battle_active", "battle lock")
	for choice: Dictionary in readonly["choices"]:
		if choice["enabled"] or choice["reason"] != "battle_active":
			_check(false, "readonly view contains an enabled choice")
			break

	var reply := Domain.prepare_growth_change(state, _growth, _battle, view, swap)
	_equal(reply["error"], null, "confirmed swap")
	if reply["state"] == null:
		return false
	var updated: Dictionary = reply["state"]
	_equal(updated["links"], {ROWAN: DEW, MIRA: CINDER}, "simultaneous exchange")
	_equal(updated["revision"], state["revision"] + 1, "revision on exchange")
	_equal(updated["members"][ROWAN], state["members"][ROWAN], "person EXP, protocols, AP, gauge, equipment and wishes preserved")
	_equal(updated["members"][MIRA]["ap"], 16, "switch clamps Mira AP")
	_equal(updated["sync"], state["sync"], "all pair history retained")
	_equal(updated["owned_lynxes"], state["owned_lynxes"], "no ownership or instance growth changes")
	_equal(updated["materials"], state["materials"], "exchange is free")
	_equal(state, before, "no input mutation")
	_reject(Domain.prepare_growth_change(updated, _growth, _battle, view, swap), "stale_view", "repeat prior exchange")
	var wrong_view := swap.duplicate()
	wrong_view["view_id"] = "closed"
	_reject(Domain.prepare_growth_change(state, _growth, _battle, view, wrong_view), "stale_view", "closed view")

	var restored := _edit(updated, {"kind": "swap_link", "unit_id": MIRA, "lynx_instance_id": DEW})
	_equal(restored["links"], state["links"], "prior links restored")
	_equal(_row(_view(restored)["members"], "unit_id", MIRA)["sync"], 96, "prior sync restored")
	_equal(restored["members"][MIRA]["ap"], 16, "increasing AP cap does not heal")
	var slot_state := _edit(restored, {"kind": "set_slot", "slot_index": 3, "unit_id": MIRA})
	_equal(slot_state["active_slots"], [ROWAN, null, null, MIRA], "set slot")
	var occupied := _view(slot_state)
	var duplicate := _choose(occupied, {"kind": "set_slot", "slot_index": 2, "unit_id": MIRA})
	_reject(Domain.prepare_growth_change(slot_state, _growth, _battle, occupied, duplicate), "growth_option_disabled", "duplicate slot")
	_equal(_edit(slot_state, {"kind": "clear_slot", "slot_index": 3})["active_slots"], state["active_slots"], "clear slot")
	return true


func _b03() -> bool:
	var state := _state()
	var original := _row(_view(state)["members"], "unit_id", ROWAN)
	_equal(original["capacity_used"], 2, "exact capacity used")
	_equal(_row(original["arts"], "art_id", "pulse")["reason"], "over_capacity", "later art above capacity")
	var view := _view(state)
	for arts in [["ember"], ["focus"], ["pulse", "pulse"], ["ghost"]]:
		_reject(Domain.prepare_growth_change(state, _growth, _battle, view, _set_inherited(view, ROWAN, arts)), "invalid_growth_command", "invalid wish")
	var desired := ["pulse", "mend"]
	var response := Domain.prepare_growth_change(state, _growth, _battle, view, _set_inherited(view, ROWAN, desired))
	_equal(response["error"], null, "change priority")
	if response["state"] == null:
		return false
	var reordered: Dictionary = response["state"]
	desired.clear()
	_equal(reordered["members"][ROWAN]["inherited_art_ids"], ["pulse", "mend"], "wish candidate owns its copy")
	_equal(reordered["members"][ROWAN]["ap"], state["members"][ROWAN]["ap"], "configuration leaves AP")
	_equal(reordered["members"][ROWAN]["link_gauge"], state["members"][ROWAN]["link_gauge"], "configuration leaves link gauge")
	_equal(Domain.build_profiles(reordered, _growth, _battle)["context"]["party_by_unit"][ROWAN]["art_ids"], ["ember", "pulse"], "wish order established")
	var alternate := _edit(reordered, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": DEW})
	var alternate_row := _row(_view(alternate)["members"], "unit_id", ROWAN)
	for art_id in ["pulse", "mend"]:
		_equal(_row(alternate_row["arts"], "art_id", art_id)["reason"], "native_art", "already-native wish")
	_equal(alternate_row["capacity_used"], 0, "native overlap costs no capacity")
	var flint := _edit(state, {"kind": "change_link", "unit_id": ROWAN, "lynx_instance_id": FLINT})
	_equal(_row(_row(_view(flint)["members"], "unit_id", ROWAN)["arts"], "art_id", "mend")["reason"], "incompatible", "job tags enforced")
	var restored := _edit(alternate, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": CINDER})
	_equal(restored["members"][ROWAN]["protocol_wins"], state["members"][ROWAN]["protocol_wins"], "link switching alone never progresses protocol")
	_equal(Domain.build_profiles(restored, _growth, _battle)["context"]["party_by_unit"][ROWAN]["art_ids"], ["ember", "pulse"], "return re-enables old configuration")

	var snapshot := _snapshot(restored)
	var grown := _return(restored, snapshot, _victory(snapshot))
	_equal(grown["error"], null, "growth updates arts")
	if grown["state"] != null:
		var arts: Dictionary = Domain.build_profiles(grown["state"], _growth, _battle)["context"]["party_by_unit"][ROWAN]
		_equal(arts["art_ids"], ["ember", "pulse", "mend"], "stage increase enables second wish")
		_equal(grown["state"]["members"][ROWAN]["learned_art_ids"], ["mend", "pulse", "ember"], "eligible victory reaches threshold")

	var cost := _growth.duplicate(true)
	cost["protocols"]["mend"]["capacity_cost"] = 3
	_equal(Domain.build_profiles(state, cost, _battle)["context"]["party_by_unit"][ROWAN]["art_ids"],
		["ember", "pulse"], "an oversized earlier wish does not block the next one")
	return true


func _inherited_view_order() -> bool:
	var state := _change_wishes(_state(), ["pulse", "mend"])
	if state.is_empty():
		return false

	var dew := _edit(state, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": DEW})
	_check_wish_rows(dew, [
		["pulse", "native", false, "native_art"],
		["mend", "native", false, "native_art"],
	], 0, ["mend", "pulse", "focus"])

	var reordered := _change_wishes(dew, ["mend", "pulse"])
	if reordered.is_empty():
		return false
	_check_wish_rows(reordered, [
		["mend", "native", false, "native_art"],
		["pulse", "native", false, "native_art"],
	], 0, ["mend", "pulse", "focus"])
	var restored := _edit(reordered, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": CINDER})
	_check_wish_rows(restored, [
		["mend", "inherited", true, null],
		["pulse", "inherited", false, "over_capacity"],
	], 2, ["ember", "mend"])

	# At stage 0 Dew has Mend, while Pulse is available through inheritance.
	state["owned_lynxes"][DEW]["learning"] = 19
	var mixed := _edit(state, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": DEW})
	_check_wish_rows(mixed, [
		["pulse", "inherited", true, null],
		["mend", "native", false, "native_art"],
	], 2, ["mend", "focus", "pulse"])
	var removed := _change_wishes(mixed, ["pulse"])
	if removed.is_empty():
		return false
	_check_wish_rows(removed, [["pulse", "inherited", true, null]], 2, ["mend", "focus", "pulse"])
	var mend := _row(_row(_view(removed)["members"], "unit_id", ROWAN)["arts"], "art_id", "mend")
	_equal([mend["origin"], mend["configured"], mend["enabled"], mend["reason"]],
		["native", false, true, null], "removed wish leaves an enabled native art")
	restored = _edit(removed, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": CINDER})
	_check_wish_rows(restored, [["pulse", "inherited", true, null]], 2, ["ember", "pulse"])
	_equal(restored["members"][ROWAN]["learned_art_ids"], ["mend", "pulse"], "removing a wish preserves learned arts")
	return true


func _change_wishes(state: Dictionary, desired: Array) -> Dictionary:
	var view := _view(state)
	var reply := Domain.prepare_growth_change(state, _growth, _battle, view, _set_inherited(view, ROWAN, desired))
	_equal(reply["error"], null, "update inherited wishes")
	if reply["state"] == null:
		return {}
	_equal(reply["state"]["revision"], state["revision"] + 1, "revision advances after changing wishes")
	return reply["state"]


func _check_wish_rows(state: Dictionary, wishes: Array, used: int, combat_arts: Array) -> void:
	var member := _row(_view(state)["members"], "unit_id", ROWAN)
	var visible := []
	var seen := {}
	for row: Dictionary in member["arts"]:
		_check(not seen.has(row["art_id"]), "one view row per art")
		seen[row["art_id"]] = true
		if row["configured"]:
			visible.append([row["art_id"], row["origin"], row["enabled"], row["reason"]])
	_equal(visible, wishes, "configured rows follow wish order with current eligibility")
	_equal(state["members"][ROWAN]["inherited_art_ids"], wishes.map(func(wish: Array) -> String: return wish[0]),
		"saved wishes preserve the requested order")
	_equal(member["capacity_used"], used, "capacity counts only eligible inherited arts")
	var profiles := Domain.build_profiles(state, _growth, _battle)
	_equal(profiles["error"], null, "build combat profile")
	if profiles["context"] != null:
		_equal(profiles["context"]["party_by_unit"][ROWAN]["art_ids"], combat_arts, "combat arts keep native order first")


func _b04() -> bool:
	var state := _state()
	var snapshot := _snapshot(state)
	var result: Dictionary = _flow["independent_end_examples"]["victory"].duplicate(true)
	var before := result.duplicate(true)
	var published := {"start": _flow["start"], "context": _flow["context"], "recipients": _flow["frozen_recipients"]}
	var reply := _return(state, published, result)
	_equal(reply["error"], null, "published victory sample accepted")
	if reply["state"] == null:
		return false
	var grown: Dictionary = reply["state"]
	var expected: Dictionary = _flow["expected_after_victory_return"]
	_equal(grown["revision"], expected["revision"], "revision advances")
	_equal(grown["sync"], expected["sync"], "positive per-pair reward and saturation")
	var growth_view := _view(grown)
	for unit_id in state["roster"]:
		var row := _row(growth_view["members"], "unit_id", unit_id)
		_equal(row["exp"], expected["exp_by_unit"][unit_id], "equal EXP including reserve")
		_equal(row["level"], expected["level_by_unit"][unit_id], "multiple level thresholds")
		_equal(row["stats"]["max_hp"], expected["max_hp_by_unit"][unit_id], "combined growth")
		_equal(row["link_gauge"], expected["link_gauge_by_unit"][unit_id], "absolute final gauge")
		_equal(grown["members"][unit_id]["learned_art_ids"], expected["learned_art_ids_by_unit"][unit_id], "earned protocols")
	for instance_id in state["owned_lynxes"]:
		var row := _row(growth_view["lynxes"], "lynx_instance_id", instance_id)
		_equal(row["learning"], expected["learning_by_instance"][instance_id], "all owned get learning")
		_equal(row["stage"], expected["stage_by_instance"][instance_id], "stage thresholds by instance")
	_equal(grown["inventory"], result["inventory"], "remaining inventory")
	_equal(result, before, "return input result unchanged")
	_equal(state, _progression, "return candidate is detached")
	_reject(_return(grown, snapshot, result), "result_apply_failed", "committed return cannot use old recipients")

	var escaped := _victory(snapshot, [])
	escaped["outcome"] = "escaped"
	escaped["rewards"]["character_exp"] = {}
	escaped["lynx"]["learning_per_owned"] = 0
	escaped["lynx"]["sync_per_pair"] = 0
	escaped["lynx"]["link_gauge_by_unit"][ROWAN] = 75
	escaped["party_vitals"][ROWAN] = {"hp": 1, "ap": 0}
	escaped["inventory"]["tonic"] -= 1
	var escaped_reply := _return(state, snapshot, escaped)
	_equal(escaped_reply["error"], null, "escaped return")
	if escaped_reply["state"] != null:
		var escaped_state: Dictionary = escaped_reply["state"]
		_equal(escaped_state["members"][ROWAN]["link_gauge"], 75, "escape fixes final gauge")
		_equal(escaped_state["members"][ROWAN]["hp"], 1, "escape fixes final HP")
		_equal(escaped_state["inventory"], escaped["inventory"], "escape fixes inventory")
		_equal(escaped_state["members"][ROWAN]["exp"], state["members"][ROWAN]["exp"], "escape has no EXP")
		_equal(escaped_state["sync"], state["sync"], "escape has no sync")
		_equal(escaped_state["owned_lynxes"], state["owned_lynxes"], "escape has no learning")
	_reject(_return(state, snapshot, _flow["independent_end_examples"]["defeat"]), "result_apply_failed", "defeat does not apply")
	escaped["lynx"]["experienced_unit_ids"] = [ROWAN]
	_reject(_return(state, snapshot, escaped), "result_apply_failed", "escape cannot include experience")
	var empty_award := _victory(snapshot, [])
	empty_award["rewards"]["character_exp"] = {ROWAN: 0, MIRA: 0}
	empty_award["lynx"]["learning_per_owned"] = 0
	empty_award["lynx"]["sync_per_pair"] = 0
	var unchanged_reply := _return(state, snapshot, empty_award)
	_equal(unchanged_reply["error"], null, "valid victory with no growth or resource changes")
	_equal(unchanged_reply["state"], state, "no-op return keeps the revision and sync map")

	var result_changes := ["wrong_battle", "wrong_attempt", "vitals_cap", "negative_vitals", "extra_vitals", "missing_vitals",
		"excess_inventory", "missing_inventory", "uneven_exp", "missing_exp", "gauge_cap", "missing_gauge",
		"duplicate_experience", "experience_order", "negative_learning", "excess_learning", "missing_actions"]
	for change in result_changes:
		var bad := _victory(snapshot)
		match change:
			"wrong_battle":
				bad["battle_id"] = "other"
			"wrong_attempt":
				bad["attempt"] = 2
			"vitals_cap":
				bad["party_vitals"][ROWAN]["hp"] = 49
			"negative_vitals":
				bad["party_vitals"][ROWAN]["hp"] = -1
			"extra_vitals":
				bad["party_vitals"]["extra"] = {}
			"missing_vitals":
				bad["party_vitals"].erase(MIRA)
			"excess_inventory":
				bad["inventory"]["tonic"] += 1
			"missing_inventory":
				bad["inventory"].erase("salts")
			"uneven_exp":
				bad["rewards"]["character_exp"][MIRA] = 27
			"missing_exp":
				bad["rewards"]["character_exp"].erase(MIRA)
			"gauge_cap":
				bad["lynx"]["link_gauge_by_unit"][ROWAN] = 101
			"missing_gauge":
				bad["lynx"]["link_gauge_by_unit"].erase(MIRA)
			"duplicate_experience":
				bad["lynx"]["experienced_unit_ids"] = [ROWAN, ROWAN]
			"experience_order":
				bad["lynx"]["experienced_unit_ids"] = [MIRA, ROWAN]
			"negative_learning":
				bad["lynx"]["learning_per_owned"] = -1
			"excess_learning":
				bad["lynx"]["learning_per_owned"] = MAX_AMOUNT
			"missing_actions":
				bad.erase("available_actions")
		var unchanged := bad.duplicate(true)
		_reject(_return(state, snapshot, bad), "result_apply_failed", change)
		_equal(bad, unchanged, "invalid result unchanged")
	for change in ["owned_order", "pair", "native_ids", "context", "bad_context_number", "start_hp", "party_order", "slots", "inventory"]:
		var bad := snapshot.duplicate(true)
		match change:
			"owned_order":
				bad["recipients"]["owned_ids"].reverse()
			"pair":
				bad["recipients"]["linked_pairs"][ROWAN] = SPARE
			"native_ids":
				bad["recipients"]["native_art_ids_by_unit"][ROWAN].append("mend")
			"context":
				bad["context"]["party_by_unit"][ROWAN]["stats"]["max_hp"] += 1
			"bad_context_number":
				bad["context"]["party_by_unit"][ROWAN]["sync"] = true
			"start_hp":
				bad["start"]["party"][0]["hp"] -= 1
			"party_order":
				bad["start"]["party"].reverse()
			"slots":
				bad["start"]["active_slots"][1] = MIRA
			"inventory":
				bad["start"]["inventory"]["tonic"] += 1
		_reject(_return(state, bad, result), "result_apply_failed", change)
	_equal(state, _progression, "failed returns leave state unchanged")

	var overflow := _state()
	overflow["members"][MIRA]["exp"] = MAX_AMOUNT
	var overflow_snapshot := _snapshot(overflow)
	_reject(_return(overflow, overflow_snapshot, _victory(overflow_snapshot)), "result_apply_failed", "EXP overflow")
	_equal(overflow["members"][MIRA]["exp"], MAX_AMOUNT, "EXP not saturated or partially applied")
	var max_rev := _state()
	max_rev["revision"] = MAX_AMOUNT
	var max_snapshot := _snapshot(max_rev)
	_reject(_return(max_rev, max_snapshot, _victory(max_snapshot)), "result_apply_failed", "revision overflow")
	var max_view := _view(max_rev)
	var max_change := _choose(max_view, {"kind": "change_link", "unit_id": ROWAN, "lynx_instance_id": SPARE})
	_reject(Domain.prepare_growth_change(max_rev, _growth, _battle, max_view, max_change), "invalid_growth_command", "edit revision overflow")

	var boundaries_passed := _growth_boundaries()
	var evolution_passed := _evolution()
	return boundaries_passed and evolution_passed


func _growth_boundaries() -> bool:
	var state := _state()
	state["members"][MIRA]["hp"] = 0
	state["members"][MIRA]["ap"] = 16
	state["members"]["p_off"] = state["members"][MIRA].duplicate(true)
	state["links"]["p_off"] = FLINT
	state["sync"]["p_off"] = {FLINT: 3}
	var growth := _growth.duplicate(true)
	growth["characters"]["mira"]["growth_per_level"]["max_hp"] = -20
	growth["characters"]["mira"]["growth_per_level"]["max_ap"] = -MAX_AMOUNT
	var snapshot := _snapshot(state, growth)
	var award := _victory(snapshot)
	award["rewards"]["character_exp"] = {ROWAN: 100, MIRA: 100}
	award["lynx"]["learning_per_owned"] = 80
	award["lynx"]["sync_per_pair"] = MAX_AMOUNT
	var response := _return(state, snapshot, award, growth)
	_equal(response["error"], null, "large award with signed deltas")
	if response["state"] == null:
		return false
	var grown: Dictionary = response["state"]
	_equal(grown["members"][MIRA]["exp"], 102, "KO reserve receives EXP")
	_equal(grown["members"][MIRA]["hp"], 0, "KO survives max HP floor")
	_equal(grown["members"][MIRA]["ap"], 0, "max AP decreases and clamps safely")
	_equal(grown["members"]["p_off"]["exp"], 2, "non-roster member does not receive EXP")
	_equal(grown["sync"]["p_off"][FLINT], 3, "non-roster linked pair does not receive sync")
	_equal(grown["sync"][ROWAN][SPARE], 19, "historical pair does not receive sync")
	_equal(grown["sync"][ROWAN][CINDER], 100, "large sync award saturates safely")
	var view := _view(grown, growth)
	var cinder := _row(view["lynxes"], "lynx_instance_id", CINDER)
	var flint := _row(view["lynxes"], "lynx_instance_id", FLINT)
	_equal(cinder["stage"], 1, "evolving species stops before selection stage")
	_equal(flint["stage"], 2, "species without evolution can reach final automatic stage")
	var mira := _row(view["members"], "unit_id", MIRA)
	_equal(mira["level"], 4, "multiple thresholds reached")
	_equal(mira["next_level_exp"], null, "maximum level has no next threshold")
	_equal(mira["stats"]["max_hp"], 1, "maximum HP floor")
	_equal(mira["stats"]["max_ap"], 0, "maximum AP floor")
	var invalid := growth.duplicate(true)
	invalid["characters"]["mira"]["growth_per_level"]["max_ap"] = MAX_AMOUNT
	_reject(Domain.validate_state(grown, invalid, _battle), "invalid_state", "positive derived overflow")
	return true


func _evolution() -> bool:
	var state := _state()
	state["owned_lynxes"][CINDER]["learning"] = 44
	state["owned_lynxes"][SPARE]["learning"] = 45
	var guard := {"kind": "evolve", "lynx_instance_id": CINDER, "evolution_id": "evolve_flare_guard"}
	var sage := {"kind": "evolve", "lynx_instance_id": CINDER, "evolution_id": "evolve_flare_sage"}
	var view := _view(state)
	var choice := _choice(view, guard)
	_equal(choice["reason"], "insufficient_learning", "one below evolution threshold")
	_equal(choice["material_cost"], {"warden_core": 1}, "disabled evolution shows material cost")
	_reject(Domain.prepare_growth_change(state, _growth, _battle, view, _choose(view, guard)), "growth_option_disabled", "below threshold")
	state["owned_lynxes"][CINDER]["learning"] = 45
	state["materials"]["warden_core"] = 0
	view = _view(state)
	_equal(_choice(view, guard)["reason"], "insufficient_materials", "missing material at exact learning threshold")
	_reject(Domain.prepare_growth_change(state, _growth, _battle, view, _choose(view, guard)), "insufficient_materials", "insufficient material")
	state["materials"]["warden_core"] = 1
	var growth := _growth.duplicate(true)
	growth["species"]["cinder"]["stage_modifiers"][2]["max_hp"] = -10
	growth["species"]["cinder"]["stage_modifiers"][2]["max_ap"] = -5
	state["members"][ROWAN]["hp"] = 0
	view = _view(state, growth)
	var command := _choose(view, sage)
	var response := Domain.prepare_growth_change(state, growth, _battle, view, command)
	_equal(response["error"], null, "exact thresholds allow evolution")
	if response["state"] == null:
		return false
	var evolved: Dictionary = response["state"]
	_equal(evolved["owned_lynxes"][CINDER], {"species_id": "cinder", "learning": 45, "evolution_id": "evolve_flare_sage"}, "instance identity and learning retained")
	_equal(evolved["links"], state["links"], "links retained")
	_equal(evolved["sync"], state["sync"], "pairs retained")
	_equal(evolved["materials"]["warden_core"], 0, "consume exactly once")
	_equal(state["materials"]["warden_core"], 1, "input material inventory unchanged")
	_equal(evolved["members"][ROWAN]["hp"], 0, "evolution retains KO")
	_equal(evolved["members"][ROWAN]["ap"], 5, "evolution clamps AP")
	_equal(Domain.build_profiles(evolved, growth, _battle)["context"]["party_by_unit"][ROWAN]["job_id"], "flare_sage", "chosen job")
	_reject(Domain.prepare_growth_change(evolved, growth, _battle, view, command), "stale_view", "evolution replay")
	var after := _view(evolved, growth)
	_equal(_choice(after, guard)["reason"], "already_evolved", "second evolution blocked")
	_reject(Domain.prepare_growth_change(evolved, growth, _battle, after, _choose(after, guard)), "growth_option_disabled", "second evolution cannot consume materials")
	var evolved_spare := _edit(state, {"kind": "evolve", "lynx_instance_id": SPARE, "evolution_id": "evolve_flare_guard"}, growth)
	_equal(evolved_spare["owned_lynxes"][SPARE]["evolution_id"], "evolve_flare_guard", "unlinked instance can evolve")
	_equal(evolved_spare["links"], state["links"], "unlinked evolution leaves assignments")
	return true


func _b05() -> bool:
	var cases: Array = _flow["link_art_candidate_cases"]
	for candidate: Dictionary in cases:
		var state := _state()
		var unit_id: String = candidate["unit_id"]
		var instance_id: String = candidate["lynx_instance_id"]
		if unit_id == MIRA:
			state["links"] = {ROWAN: DEW, MIRA: CINDER}
			state["members"][MIRA]["ap"] = 16
		else:
			state["links"][unit_id] = instance_id
		state["sync"][unit_id][instance_id] = candidate["sync"]
		state["members"][unit_id]["link_gauge"] = candidate["link_gauge"]
		var profiles := Domain.build_profiles(state, _growth, _battle)
		_equal(profiles["error"], null, "independent candidate profile")
		if profiles["context"] == null:
			continue
		var profile: Dictionary = profiles["context"]["party_by_unit"][unit_id]
		_equal(profile["link_art_candidate_ids"], candidate["candidate_ids"], "B returns all job candidates")
		_equal(profile["support_ids"], ["guard_resonance"], "B returns support IDs")
		_equal(profile["sync"], candidate["sync"], "B passes through raw pair sync")
		profile["link_art_candidate_ids"].clear()
		_equal(_growth["jobs"]["vanguard"]["link_art_candidate_ids"], ["cinder_arc", "flare_bond"], "profile lists do not alias catalog")
	return true


func _b06() -> bool:
	var fixture := _json(SAMPLES + "protocol-learning.json")
	for example: Dictionary in fixture["independent_victory_cases"]:
		var state := _state()
		var art_id: String = example["art_id"]
		state["owned_lynxes"][DEW]["learning"] = 19 if example["start_stage"] == 0 else 20
		state["members"][MIRA]["hp"] = 32
		var member: Dictionary = state["members"][MIRA]
		if example["wins_before"] > 0:
			member["protocol_wins"][art_id] = example["wins_before"]
		if example["learned_before"]:
			member["learned_art_ids"].append(art_id)
		var snapshot := _snapshot(state)
		var response := _return(state, snapshot, _victory(snapshot, [MIRA]))
		_equal(response["error"], null, "independent protocol case")
		if response["state"] == null:
			continue
		var updated: Dictionary = response["state"]["members"][MIRA]
		_equal(updated["protocol_wins"].get(art_id, 0), example["wins_after"], "progress follows start-time native unlock")
		_equal(art_id in updated["learned_art_ids"], example["learned_after"], "threshold learning")
		_equal(_row(_view(response["state"])["lynxes"], "lynx_instance_id", DEW)["stage"], example["end_stage"], "stage after rewards")
	var state := _state()
	state["members"][MIRA]["protocol_wins"]["pulse"] = 1
	var snapshot := _snapshot(state)
	var won := _return(state, snapshot, _victory(snapshot, [ROWAN]))
	_equal(won["error"], null, "unexperienced reserve reward")
	if won["state"] != null:
		_equal(won["state"]["members"][MIRA]["protocol_wins"]["pulse"], 1, "no protocol without eligible command")
	var changed := _edit(state, {"kind": "change_link", "unit_id": MIRA, "lynx_instance_id": SPARE})
	var restored := _edit(changed, {"kind": "change_link", "unit_id": MIRA, "lynx_instance_id": DEW})
	_equal(restored["members"][MIRA]["protocol_wins"], {"pulse": 1}, "switching keeps progress")
	_equal(restored["members"][MIRA]["learned_art_ids"], [], "switching back does not grant art")

	state["members"][ROWAN]["learned_art_ids"] = ["mend"]
	state["members"][ROWAN]["protocol_wins"].erase("pulse")
	state["members"][ROWAN]["inherited_art_ids"] = ["mend"]
	state["owned_lynxes"][CINDER]["learning"] = 45
	state["owned_lynxes"][CINDER]["evolution_id"] = "evolve_flare_sage"
	snapshot = _snapshot(state)
	_equal(snapshot["recipients"]["native_art_ids_by_unit"][ROWAN], ["ember", "pulse"], "inherited art excluded from frozen list")
	var response := _return(state, snapshot, _victory(snapshot))
	_equal(response["error"], null, "native protocol with wrong species")
	if response["state"] != null:
		_equal(response["state"]["members"][ROWAN]["protocol_wins"].get("pulse"), null, "wrong species does not progress native pulse")
	var inherited_forgery := snapshot.duplicate(true)
	inherited_forgery["recipients"]["native_art_ids_by_unit"][ROWAN].append("mend")
	_reject(_return(state, inherited_forgery, _victory(snapshot)), "result_apply_failed", "inherited art excluded even from altered frozen list")

	var growth := _growth.duplicate(true)
	growth["protocols"]["pulse"]["source_species_ids"].append("cinder")
	state["members"][ROWAN]["protocol_wins"]["pulse"] = 1
	state["owned_lynxes"][CINDER]["evolution_id"] = "evolve_flare_guard"
	snapshot = _snapshot(state, growth)
	response = _return(state, snapshot, _victory(snapshot), growth)
	_equal(response["error"], null, "same species evolution lacking native pulse")
	if response["state"] != null:
		_equal(response["state"]["members"][ROWAN]["protocol_wins"]["pulse"], 1, "progress depends on the evolved job")
	return true


func _b07() -> bool:
	var sample := _json(SAMPLES + "equipment-compatibility.json")
	var state := _state()
	var changed := _edit(state, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": DEW})
	var restored := _edit(changed, {"kind": "swap_link", "unit_id": ROWAN, "lynx_instance_id": CINDER})
	var states := [state, changed, restored]
	for index in range(states.size()):
		var step: Dictionary = sample["steps"][index]
		var current: Dictionary = states[index]
		var equipment := Domain.evaluate_equipment(sample["equipment_ids"], step["job_id"], _growth)
		_equal(equipment["error"], null, "equipment evaluation")
		_equal(equipment["equipment"], step["expected_equipment"], "equipment matches sample at step %d" % index)
		_equal(current["members"][ROWAN]["equipment_ids"], sample["equipment_ids"], "equipment settings held")
		_equal(_row(_view(current)["members"], "unit_id", ROWAN)["equipment"], step["expected_equipment"], "member view agrees with equipment API")
	var unlinked := Domain.evaluate_equipment(["heat_band"], null, _growth)
	_equal(unlinked["equipment"][0]["reason"], "incompatible_equipment", "unlinked capability set is empty")
	_reject(Domain.evaluate_equipment(["ghost"], "vanguard", _growth), "invalid_state", "unknown equipment", "equipment")
	_reject(Domain.evaluate_equipment(["heat_band", "heat_band"], "vanguard", _growth), "invalid_state", "duplicate wish", "equipment")
	_reject(Domain.evaluate_equipment(["heat_band"], "ghost", _growth), "invalid_state", "unknown job", "equipment")
	state["members"][ROWAN]["equipment_ids"] = ["ghost"]
	_reject(Domain.validate_state(state, _growth, _battle), "invalid_state", "invalid saved equipment")
	return true


func _b08() -> bool:
	var example := _json(SAMPLES + "initialization.json")
	var party: Dictionary = Validation.validate_start(_json("res://" + example["v1_start_path"]), _battle)["start"]
	party["exp"] = {ROWAN: 0, MIRA: 0}
	var initial_reply := GrowthCatalog.load_initial()
	_equal(initial_reply["error"], null, "load initial data")
	var initial: Dictionary = initial_reply["initial"]
	_equal(initial, example["initial"], "initial data mirrors sample")
	var reply := Domain.initialize_from_v1(party, initial, _growth, _battle)
	_equal(reply["error"], null, "new party migration")
	if reply["state"] == null:
		return false
	var state: Dictionary = reply["state"]
	_equal(state["revision"], 0, "initial revision")
	_equal(state["sync"], {}, "no initial history")
	_equal(state["links"], example["expected_initial_excerpt"]["links"], "initial linked IDs")
	_equal(state["active_slots"], party["active_slots"], "all four slots copied")
	_equal(state["inventory"], party["inventory"], "inventory copied")
	_equal(state["materials"], initial["materials"], "material inventory separate")
	for row: Dictionary in party["party"]:
		var unit_id: String = row["unit_id"]
		var member: Dictionary = state["members"][unit_id]
		_equal(member["hp"], row["hp"], "legacy HP retained")
		_equal(member["ap"], row["ap"], "legacy AP retained")
		_equal(member["character_id"], row["character_id"], "legacy character ID retained")
		_equal(member["exp"], 0, "legacy EXP starts at zero")
		_equal(member["link_gauge"], 0, "new character gauge starts at zero")
		_equal(member["equipment_ids"], [], "empty equipment wishes")
		_equal(member["inherited_art_ids"], [], "empty art wishes")
		_equal(member["learned_art_ids"], [], "no protocols inherited at initialization")
		_equal(member["protocol_wins"], {}, "empty progress")
		_equal(state["owned_lynxes"][row["lynx_id"]], {
			"species_id": initial["species_by_instance"][row["lynx_id"]], "learning": 0, "evolution_id": null,
		}, "explicit mapping with fresh instance progress")
	for instance_id in [SPARE, FLINT]:
		_equal(state["owned_lynxes"][instance_id], initial["unlinked_instances"][instance_id], "initial reserve instance")
	state["owned_lynxes"][SPARE]["learning"] += 1
	_equal(initial["unlinked_instances"][SPARE]["learning"], 0, "initial data detached")
	state["inventory"]["tonic"] -= 1
	_equal(party["inventory"]["tonic"], 3, "v1 inventory detached")
	party["exp"] = {ROWAN: 45, MIRA: 2}
	reply = Domain.initialize_from_v1(party, initial, _growth, _battle)
	_equal(reply["error"], null, "save migration")
	if reply["state"] != null:
		_equal(reply["state"]["members"][ROWAN]["exp"], 45, "nonzero saved EXP")
		_equal(_row(_view(reply["state"])["members"], "unit_id", ROWAN)["level"], 3, "saved EXP drives derived level")
		_equal(reply["state"]["members"][ROWAN]["hp"], 44, "save migration does not restore health")

	for change in ["missing_exp", "extra_exp", "bad_exp", "missing_species", "extra_species", "unknown_species",
		"duplicate_lynx", "unlinked_overlap", "unknown_character", "bad_vitals", "bad_slot", "bad_initial_instance"]:
		var old := party.duplicate(true)
		var definitions := initial.duplicate(true)
		match change:
			"missing_exp":
				old["exp"].erase(MIRA)
			"extra_exp":
				old["exp"]["ghost"] = 0
			"bad_exp":
				old["exp"][ROWAN] = MAX_AMOUNT + 1
			"missing_species":
				definitions["species_by_instance"].erase(CINDER)
			"extra_species":
				definitions["species_by_instance"][SPARE] = "cinder"
			"unknown_species":
				definitions["species_by_instance"][DEW] = "ghost"
			"duplicate_lynx":
				old["party"][1]["lynx_id"] = CINDER
			"unlinked_overlap":
				definitions["unlinked_instances"][CINDER] = definitions["unlinked_instances"][SPARE]
			"unknown_character":
				old["party"][0]["character_id"] = "ghost"
			"bad_vitals":
				old["party"][0]["hp"] = 45
			"bad_slot":
				old["active_slots"][3] = "ghost"
			"bad_initial_instance":
				definitions["unlinked_instances"][SPARE]["evolution_id"] = "evolve_flare_sage"
		var old_copy := old.duplicate(true)
		var initial_copy := definitions.duplicate(true)
		_reject(Domain.initialize_from_v1(old, definitions, _growth, _battle), "checkpoint_restore_failed", change)
		_equal(old, old_copy, "failed v1 input unchanged")
		_equal(definitions, initial_copy, "failed initial input unchanged")

	return _four_slots(example["legacy_four_slot_case"])


func _four_slots(example: Dictionary) -> bool:
	var source := _json("res://" + example["v1_start_path"])
	var checked := Validation.validate_start(source, _battle)
	_equal(checked["error"], null, "v1 six-member start remains valid")
	var old: Dictionary = checked["start"]
	_equal(old["party"].map(func(row: Dictionary) -> String: return row["unit_id"]), example["expected_party_order"], "v1 party order")
	_equal(old["active_slots"], example["expected_active_slots"], "v1 four active slots")
	_equal(old["strength_overrides"], example["expected_strength_overrides"], "v1 both sides' overrides")
	var session := BattleSession.create(source, _battle, func(_tag: String) -> float: return 0.5)
	_equal(session["error"], null, "v1 start loads with existing factory")
	_equal(session["session"].get_snapshot()["reserve_ids"], example["expected_reserve_ids"], "v1 reserve order")

	# The six-member v1 fixture is not a 004 migration fixture. Use explicit 004
	# definitions, separate unit/instance IDs, and the same character definition twice.
	var state := _state()
	for row: Dictionary in old["party"].slice(2):
		var unit_id: String = row["unit_id"]
		var instance_id: String = row["lynx_id"]
		state["members"][unit_id] = state["members"][ROWAN].duplicate(true)
		state["members"][unit_id]["hp"] = 47
		state["owned_lynxes"][instance_id] = {"species_id": "cinder", "learning": 20, "evolution_id": null}
		state["roster"].append(unit_id)
		state["links"][unit_id] = instance_id
	state["active_slots"] = [null, null, null, null]
	var snapshot := _snapshot(state)
	snapshot["start"]["active_slots"] = example["expected_active_slots"]
	snapshot["start"]["strength_overrides"]["e1"] = 32
	_equal(snapshot["context"]["party_by_unit"].size(), 6, "004 profiles include six roster units")
	_equal(snapshot["context"]["party_by_unit"][ROWAN]["stats"]["max_hp"], 48, "004 cap per unit")
	_equal(snapshot["context"]["party_by_unit"]["p_lena"]["stats"]["max_hp"], 51, "same definition, different stage cap")
	var response := _return(state, snapshot, _victory(snapshot))
	_equal(response["error"], null, "004 fallback fills four active slots")
	if response["state"] != null:
		_equal(response["state"]["active_slots"], state["active_slots"], "fallback does not change chosen slots")
		_equal(response["state"]["members"]["p_nilo"]["exp"], 46, "004 second reserve receives EXP")
	return true
