extends RefCounted

const Data := preload("res://src/data/battle/lynx_battle_data.gd")

var _profiles: Dictionary
var _rules: Dictionary
var _gauge := {}
var _field_id_by_enemy := {}
var _fields := {}
var _experienced := {}
var _support_round_by_unit := {}
var _learning_reward := 0
var _sync_reward := 0


func _init(profiles: Dictionary, rules: Dictionary, enemy_slots: Array) -> void:
	_profiles = profiles
	_rules = rules
	for id in profiles:
		_gauge[id] = profiles[id]["link_gauge"]
		_support_round_by_unit[id] = {}
	for slot in enemy_slots:
		var enemy: Dictionary = rules["enemies"].get(slot["enemy_id"], {})
		_learning_reward += enemy.get("learning", 0)
		_sync_reward += enemy.get("sync", 0)
		var definition: Variant = enemy.get("field")
		if definition != null:
			var field_id: String = "field/" + slot["unit_id"]
			_field_id_by_enemy[slot["unit_id"]] = field_id
			_fields[field_id] = {"definition": definition, "current": definition["maximum"], "restore_round": 0}


func snapshot(round_number: int) -> Dictionary:
	var party := {}
	for id in _profiles:
		party[id] = {
			"link_gauge": _gauge[id], "link_gauge_max": _rules["link_gauge_max"],
			"sync": _profiles[id]["sync"], "job_id": _profiles[id]["job_id"],
		}
	var fields := {}
	for id in _fields:
		var field: Dictionary = _fields[id]
		fields[id] = {
			"current": field["current"], "maximum": field["definition"]["maximum"],
			"state": "active" if field["restore_round"] == 0 else "broken",
			"break_rounds_remaining": maxi(0, field["restore_round"] - round_number),
		}
	return {"version": 1, "party": party, "fields": fields, "field_id_by_enemy": _field_id_by_enemy.duplicate()}


func result(outcome: String, party_order: Array) -> Dictionary:
	var gauges := {}
	var experienced := []
	for id in party_order:
		gauges[id] = _gauge[id]
		if outcome == "victory" and _experienced.has(id):
			experienced.append(id)
	return {
		"version": 1, "link_gauge_by_unit": gauges, "experienced_unit_ids": experienced,
		"learning_per_owned": _learning_reward if outcome == "victory" else 0,
		"sync_per_pair": _sync_reward if outcome == "victory" else 0,
	}


func link_art_ids(unit_id: String) -> Array:
	var profile: Dictionary = _profiles[unit_id]
	var ids := []
	for id in profile["link_art_candidate_ids"]:
		var lock: Variant = _rules["link_arts"][id]["pair_lock"]
		if lock == null or (unit_id == lock["unit_id"] and profile["lynx_instance_id"] == lock["lynx_instance_id"]):
			ids.append(id)
	return ids


func link_art(art_id: String) -> Dictionary:
	return _rules["link_arts"][art_id]


func link_art_reason(unit_id: String, art: Dictionary, target_reason: Variant) -> Variant:
	if _profiles[unit_id]["sync"] < art["min_sync"]:
		return "insufficient_sync"
	if _gauge[unit_id] < art["gauge_cost"]:
		return "no_link_gauge"
	return target_reason


func power_multiplier(unit_id: String, art: Dictionary) -> float:
	return 1.0 + (float(_profiles[unit_id]["sync"]) / _rules["sync_max"]) * (art["sync_power_bonus_percent"] / 100.0)


func enemy_action(unit_id: String, attack: Dictionary) -> Dictionary:
	var field_id: Variant = _field_id_by_enemy.get(unit_id)
	if field_id != null and _fields[field_id]["restore_round"] == 0:
		return _rules["enemy_actions"][_fields[field_id]["definition"]["dependent_action_id"]]
	return attack


func pay_link_cost(unit_id: String, cost: int, events: Array, emit: Callable) -> void:
	var before: int = _gauge[unit_id]
	_gauge[unit_id] -= cost
	_emit_gauge(unit_id, before, "cost", events, emit)


func after_resolve(
		unit_id: String, option_id: String, action: Dictionary, round_number: int, events: Array, emit: Callable
) -> void:
	if not _profiles.has(unit_id):
		return
	_experienced[unit_id] = true

	var kind: String = action["kind"]
	var interference: Variant = null
	match kind:
		"art":
			interference = _rules["art_interference"].get(option_id.trim_prefix("art/"))
		"link_art":
			interference = link_art(option_id.trim_prefix("link_art/"))["interference"]

	var contributed := false
	for target in action["targets"]:
		if (interference != null and target["hit"] and target["hp_after"] > 0
				and _interfere(unit_id, target["target_id"], interference, round_number, events, emit)):
			contributed = true
		contributed = contributed or target["hp_before"] != target["hp_after"] or target["ap_before"] < target["ap_after"]

	var gain: Dictionary = _rules["gauge_gain"]
	var before: int = _gauge[unit_id]
	_add_gauge(unit_id, gain["base_by_kind"].get(kind, 0))
	if contributed and kind in Data.CONTRIBUTING_KINDS:
		_add_gauge(unit_id, gain["effective_bonus"])
	_emit_gauge(unit_id, before, "action", events, emit)
	if kind == "guard":
		_support(unit_id, round_number, events, emit)


func _add_gauge(unit_id: String, amount: int) -> void:
	_gauge[unit_id] += mini(amount, _rules["link_gauge_max"] - _gauge[unit_id])


func _emit_gauge(unit_id: String, before: int, cause: String, events: Array, emit: Callable) -> void:
	if before != _gauge[unit_id]:
		emit.call(events, "link_gauge_changed", unit_id, {"before": before, "after": _gauge[unit_id], "cause": cause})


func _support(unit_id: String, round_number: int, events: Array, emit: Callable) -> void:
	var profile: Dictionary = _profiles[unit_id]
	var last_round: Dictionary = _support_round_by_unit[unit_id]
	for id in profile["support_ids"]:
		var support: Dictionary = _rules["supports"][id]
		if profile["sync"] < support["min_sync"] or last_round.get(id, 0) == round_number:
			continue
		last_round[id] = round_number
		var before: int = _gauge[unit_id]
		_add_gauge(unit_id, support["gauge_gain"])
		if before != _gauge[unit_id]:
			emit.call(events, "lynx_support_triggered", unit_id, {"support_id": id, "lynx_instance_id": profile["lynx_instance_id"]})
			_emit_gauge(unit_id, before, "support", events, emit)


func _interfere(
		actor_id: String, target_id: String, interference: Dictionary, round_number: int, events: Array, emit: Callable
) -> bool:
	var field_id: Variant = _field_id_by_enemy.get(target_id)
	if field_id == null:
		return false
	var field: Dictionary = _fields[field_id]
	if field["restore_round"] != 0:
		return false
	var before: int = field["current"]
	var affinity: int = field["definition"]["affinity_percent"].get(interference["channel"], 100)
	var amount := _interference_amount(interference["power"], affinity, before)
	if amount == 0:
		return false
	field["current"] -= amount
	emit.call(events, "field_changed", actor_id, {
		"field_id": field_id, "target_id": target_id, "before": before, "after": field["current"], "cause": "interference",
	})
	if field["current"] == 0:
		field["restore_round"] = round_number + field["definition"]["break_rounds"] + 1
		emit.call(events, "law_break_started", actor_id, {
			"field_id": field_id, "target_id": target_id, "restore_round": field["restore_round"],
		})
	return true


@warning_ignore("integer_division")
static func _interference_amount(power: int, affinity: int, limit: int) -> int:
	if affinity == 0:
		return 0
	# Divide before multiplying and saturate at the current field value.
	var whole := power / 100
	if whole > limit / affinity:
		return limit
	var scaled := whole * affinity
	var remainder := power % 100
	var fraction := remainder * (affinity / 100) + remainder * (affinity % 100) / 100
	return scaled + mini(limit - scaled, fraction)


func restore_fields(living_enemies: Array, round_number: int, events: Array, emit: Callable) -> void:
	for target_id in living_enemies:
		var field_id: Variant = _field_id_by_enemy.get(target_id)
		if field_id == null:
			continue
		var field: Dictionary = _fields[field_id]
		if field["restore_round"] != round_number:
			continue
		field["restore_round"] = 0
		field["current"] = field["definition"]["maximum"]
		emit.call(events, "field_changed", null, {
			"field_id": field_id, "target_id": target_id, "before": 0, "after": field["current"], "cause": "restore",
		})
		emit.call(events, "law_break_ended", null, {"field_id": field_id, "target_id": target_id})
