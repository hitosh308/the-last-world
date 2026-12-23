extends RefCounted

const State := preload("res://src/data/lynx/growth_state.gd")
const Profiles := preload("res://src/domain/lynx/growth_profiles.gd")
const Edits := preload("res://src/domain/lynx/growth_edits.gd")
const BattleReturn := preload("res://src/domain/lynx/battle_return.gd")


static func initialize_from_v1(party: Variant, initial: Variant, growth_catalog: Variant, battle_catalog: Variant) -> Dictionary:
	var checked := State.checked_catalogs(growth_catalog, battle_catalog)
	if checked["error"] != null:
		return {"state": null, "error": checked["error"]}
	return State.initialize(party, initial, checked["growth"], checked["battle"])


static func validate_state(state: Variant, growth_catalog: Variant, battle_catalog: Variant) -> Dictionary:
	var checked := State.checked_inputs(state, growth_catalog, battle_catalog)
	return {"state": checked.get("state"), "error": checked["error"]}


## Upgrade a saved growth state after initialize_from_v1, or restore an existing v2 state.
static func upgrade_to_v2(state: Variant, growth_catalog: Variant, battle_catalog: Variant) -> Dictionary:
	var checked := State.checked_inputs(state, growth_catalog, battle_catalog, true)
	if checked["error"] != null:
		return {"state": null, "error": checked["error"]}
	State.add_equipment(checked["state"])
	return {"state": checked["state"], "error": null}


static func build_profiles(state: Variant, growth_catalog: Variant, battle_catalog: Variant) -> Dictionary:
	var checked := State.checked_inputs(state, growth_catalog, battle_catalog)
	if checked["error"] != null:
		return {"context": null, "strength_overrides": null, "native_art_ids_by_unit": null, "error": checked["error"]}
	return Profiles.build(checked["state"], checked["growth"], checked["battle"])


static func evaluate_equipment(equipment_ids: Variant, job_id: Variant, growth_catalog: Variant) -> Dictionary:
	return Edits.evaluate_equipment(equipment_ids, job_id, growth_catalog)


static func build_growth_view(state: Variant, growth_catalog: Variant, battle_catalog: Variant, view_id: Variant, editable: Variant) -> Dictionary:
	var checked := State.checked_inputs(state, growth_catalog, battle_catalog)
	if checked["error"] != null:
		return {"view": null, "error": checked["error"]}
	return Edits.build_view(checked["state"], checked["growth"], checked["battle"], view_id, editable)


static func prepare_growth_change(state: Variant, growth_catalog: Variant, battle_catalog: Variant,
		view: Variant, command: Variant) -> Dictionary:
	var checked := State.checked_inputs(state, growth_catalog, battle_catalog)
	if checked["error"] != null:
		return {"state": null, "error": checked["error"]}
	return Edits.prepare(checked["state"], checked["growth"], checked["battle"], view, command)


## The caller owns battle and attempt identity, return authorization, and atomic application.
## Pass the frozen encounter's {map_id, loot_seed} to include v2 equipment awards in the candidate.
static func prepare_battle_return(state: Variant, growth_catalog: Variant, battle_catalog: Variant,
		start: Variant, context: Variant, recipients: Variant, result: Variant,
		loot_context: Variant = null, recover_on_victory: bool = false) -> Dictionary:
	var checked := State.checked_inputs(state, growth_catalog, battle_catalog)
	if checked["error"] != null:
		return {"state": null, "error": checked["error"]}
	return BattleReturn.prepare(checked["state"], checked["growth"], checked["battle"], start, context, recipients,
		result, loot_context, recover_on_victory)
