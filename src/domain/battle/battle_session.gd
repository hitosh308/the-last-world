extends RefCounted

const Validation := preload("res://src/data/battle/battle_validation.gd")
const Effects := preload("res://src/domain/battle/battle_effects.gd")
const LynxData := preload("res://src/data/battle/lynx_battle_data.gd")
const LynxBattle := preload("res://src/domain/battle/lynx_battle.gd")

var _lynx: LynxBattle
var _battle_id: String
var _attempt: int
var _catalog: Dictionary
var _formation: Dictionary
var _linked_part: Dictionary
var _repair_charges := 0
var _roll: Callable
var _units := {}
var _party_order: Array = []
var _enemy_order: Array = []
var _active_slots: Array = []
var _inventory := {}
var _turn_order: Array = []
var _request: Variant
var _pending := {}
var _actor_id: Variant
var _result: Variant
var _round := 0
var _revision := 0
var _seq := 0
var _phase := "round_start"
var _advancing := false


static func create(start: Dictionary, catalog: Dictionary, roll: Callable) -> Dictionary:
	var checked_catalog := Validation.validate_catalog(catalog)
	if checked_catalog["error"] != null:
		return {"session": null, "error": checked_catalog["error"]}
	var checked_start := Validation.validate_start(start, checked_catalog["catalog"])
	if checked_start["error"] != null:
		return {"session": null, "error": checked_start["error"]}
	if not roll.is_valid():
		return {"session": null, "error": Validation.error("invalid_start", "Expected a valid roll Callable.", "roll")}
	var session := new()
	session._setup(checked_start["start"], checked_catalog["catalog"], roll)
	return {"session": session, "error": null}


static func create_lynx(
		start: Dictionary, catalog: Dictionary, context: Variant, rules: Variant, roll: Callable
) -> Dictionary:
	var checked_catalog := Validation.validate_catalog(catalog)
	if checked_catalog["error"] != null:
		return {"session": null, "error": checked_catalog["error"]}
	var checked_rules := LynxData.validate_rules(rules, checked_catalog["catalog"])
	if checked_rules["error"] != null:
		return {"session": null, "error": checked_rules["error"]}
	var checked_start := LynxData.validate_lynx_start(start, context, checked_catalog["catalog"], checked_rules["rules"])
	if checked_start["error"] != null:
		return {"session": null, "error": checked_start["error"]}
	if not roll.is_valid():
		return {"session": null, "error": Validation.error("invalid_start", "Expected a valid roll Callable.", "roll")}
	var session := new()
	session._setup(checked_start["start"], checked_catalog["catalog"], roll, checked_start["profiles"])
	session._lynx = LynxBattle.new(checked_start["profiles"], checked_rules["rules"], session._formation["enemy_slots"])
	return {"session": session, "error": null}


func _setup(start: Dictionary, catalog: Dictionary, roll: Callable, profiles: Dictionary = {}) -> void:
	_battle_id = start["battle_id"]
	_attempt = start["attempt"]
	_catalog = catalog
	_formation = catalog["formations"][start["formation_id"]]
	_linked_part = _formation.get("linked_part", {})
	_repair_charges = _linked_part.get("charges", 0)
	_active_slots = start["active_slots"]
	_inventory = start["inventory"]
	_roll = roll

	var strengths: Dictionary = start["strength_overrides"]
	for member in start["party"]:
		var id: String = member["unit_id"]
		var definition: Dictionary = catalog["characters"][member["character_id"]]
		if profiles.has(id):
			var profile: Dictionary = profiles[id]
			definition = definition.merged({"stats": profile["stats"], "art_ids": profile["art_ids"]}, true)
		_party_order.append(id)
		_units[id] = _unit(definition, "party", member["lynx_name"], member["hp"], member["ap"], strengths.get(id))
	for slot in _formation["enemy_slots"]:
		var id: String = slot["unit_id"]
		var definition: Dictionary = catalog["enemies"][slot["enemy_id"]]
		var stats: Dictionary = definition["stats"]
		_enemy_order.append(id)
		_units[id] = _unit(definition, "enemy", null, stats["max_hp"], stats["max_ap"], strengths.get(id))


func _unit(
		definition: Dictionary, side: String, lynx_name: Variant, hp: int, ap: int, strength: Variant
) -> Dictionary:
	return {
		"definition": definition, "stats": definition["stats"], "side": side, "lynx_name": lynx_name,
		"hp": hp, "ap": ap, "guarding": false, "strength": strength if strength != null else definition["strength"],
	}


func get_snapshot() -> Dictionary:
	var views := {}
	for id in _units:
		var unit: Dictionary = _units[id]
		views[id] = {
			"name": unit["definition"]["name"], "side": unit["side"], "lynx_name": unit["lynx_name"],
			"hp": unit["hp"], "max_hp": unit["stats"]["max_hp"], "ap": unit["ap"], "max_ap": unit["stats"]["max_ap"],
			"ko": unit["hp"] == 0, "guarding": unit["guarding"],
		}
	var snapshot := {
		"battle_id": _battle_id, "attempt": _attempt, "revision": _revision,
		"encounter_name": _formation["name"], "encounter_kind": _formation["kind"],
		"phase": _phase, "round": _round, "actor_id": _actor_id, "units": views,
		"active_slots": _active_slots.duplicate(), "enemy_order": _enemy_order.duplicate(), "reserve_ids": _reserve_ids(),
		"turn_order": _turn_order.duplicate(), "request": _request.duplicate(true) if _request != null else null,
		"outcome": null if _result == null else _result["outcome"],
	}
	if _lynx != null:
		snapshot["lynx"] = _lynx.snapshot(_round)
	if not _linked_part.is_empty():
		snapshot["linked_part"] = {"kind": _linked_part["kind"], "operational": _part_operational(),
			"repair_charges": _repair_charges, "interference": _round % 2 == 1}
	return snapshot


func get_result() -> Variant:
	return _result.duplicate(true) if _result != null else null


func submit(intent: Dictionary) -> Dictionary:
	for key in ["battle_id", "request_id", "actor_id", "option_id"]:
		if not Validation.is_id(intent.get(key)):
			return _reject("invalid_intent", "Expected an ID.", key)
	if not intent.get("attempt") is int:
		return _reject("invalid_intent", "Expected an integer attempt.", "attempt")
	var selected: Variant = intent.get("selected_target_id")
	if not intent.has("selected_target_id") or (selected != null and not Validation.is_id(selected)):
		return _reject("invalid_intent", "Expected null or a target ID.", "selected_target_id")

	if _request == null or _advancing or intent["request_id"] != _request["request_id"]:
		return _reject("stale_request", "The command request is no longer active.", "request_id")
	for key in ["battle_id", "attempt", "actor_id"]:
		var expected: Variant = _request[key] if key == "actor_id" else (_battle_id if key == "battle_id" else _attempt)
		if intent[key] != expected:
			return _reject("stale_request", "The command request is no longer active.", key)

	for option in _request["options"]:
		if option["option_id"] == intent["option_id"]:
			return _accept_option(option, selected)
	return _reject("unknown_option", "The command option does not exist.", "option_id")


func _accept_option(option: Dictionary, selected: Variant) -> Dictionary:
	if not option["enabled"]:
		return _reject("option_disabled", "The command option is disabled.", "option_id")
	var targets: Array = option["target_ids"]
	if option["target_mode"] == "choose_one":
		if selected not in targets:
			return _reject("invalid_target", "Select one of the offered targets.", "selected_target_id")
		targets = [selected]
	elif selected != null:
		return _reject("invalid_target", "This command does not accept an explicit target.", "selected_target_id")
	_pending = {"option": option, "targets": targets}
	_request = null
	_phase = "resolve"
	return _success([])


func advance() -> Dictionary:
	if _advancing or _phase in ["awaiting_command", "finished"]:
		return _reject("invalid_phase", "The battle cannot advance in its current phase.")
	_advancing = true
	var events: Array = []
	match _phase:
		"round_start":
			_start_round(events)
		"turn_start":
			_start_turn(events)
		"resolve":
			_resolve(events)
		"after_action":
			_after_action(events)
	_advancing = false
	return _success(events)


func _success(events: Array) -> Dictionary:
	_revision += 1
	return {"ok": true, "snapshot": get_snapshot(), "events": events, "error": null}


func _reject(code: String, message: String, path: Variant = null) -> Dictionary:
	return {"ok": false, "snapshot": get_snapshot(), "events": [], "error": Validation.error(code, message, path)}


func _emit(events: Array, type: String, actor: Variant, data: Dictionary) -> void:
	_seq += 1
	events.append({"seq": _seq, "round": _round, "type": type, "actor_id": actor, "data": data})


func _start_round(events: Array) -> void:
	_round += 1
	var initiative := []
	for id in _living(_active_slots) + _living(_enemy_order):
		if id == _linked_part.get("part_id"):
			continue
		initiative.append({
			"id": id, "speed": _units[id]["stats"]["speed"],
			"bonus": floori(_roll.call("initiative") * 11.0) - 5, "index": initiative.size(),
		})
	initiative.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		# Compare differences so even the highest valid speed can receive a positive bonus.
		var speed_difference: int = a["speed"] - b["speed"]
		var bonus_difference: int = b["bonus"] - a["bonus"]
		if speed_difference == bonus_difference:
			return a["index"] < b["index"]
		return speed_difference > bonus_difference
	)
	for entry in initiative:
		_turn_order.append(entry["id"])
	_phase = "turn_start"
	_emit(events, "round_started", null, {"order": _turn_order.duplicate()})
	_apply_linked_part(events)
	if _lynx != null:
		_lynx.restore_fields(_living(_enemy_order), _round, events, _emit)


func _apply_linked_part(events: Array) -> void:
	if not _part_operational():
		return
	var id: String = _linked_part["core_id"]
	var core: Dictionary = _units[id]
	if _linked_part["kind"] == "interference":
		if _round % 2 == 1:
			_emit(events, "part_interference", id, {})
		return
	var recovered := mini(_linked_part["amount"], core["stats"]["max_hp"] - core["hp"])
	if _repair_charges > 0 and recovered > 0:
		core["hp"] += recovered
		_repair_charges -= 1
		_emit(events, "part_repair", id, {"hp": core["hp"], "amount": recovered, "charges": _repair_charges})


func _part_operational() -> bool:
	return (not _linked_part.is_empty()
		and _units[_linked_part["part_id"]]["hp"] > 0 and _units[_linked_part["core_id"]]["hp"] > 0)


func _start_turn(events: Array) -> void:
	_actor_id = _turn_order.pop_front()
	var actor: Dictionary = _units[_actor_id]
	if actor["guarding"]:
		actor["guarding"] = false
		_emit(events, "guard_expired", _actor_id, {})
	_emit(events, "turn_started", _actor_id, {})
	if actor["side"] == "party":
		_request = {
			"request_id": "%s:%d:%d" % [_battle_id, _attempt, _revision + 1],
			"actor_id": _actor_id, "options": _options(actor),
		}
		_phase = "awaiting_command"
	else:
		var definition: Dictionary = actor["definition"]["attack"]
		if _lynx != null:
			definition = _lynx.enemy_action(_actor_id, definition)
		var attack := _action_option("attack", "attack", definition, actor)
		_pending = {"option": attack, "targets": [attack["target_ids"][0]], "definition": definition}
		_phase = "resolve"


func _options(actor: Dictionary) -> Array:
	var options := [_action_option("attack", "attack", actor["definition"]["attack"], actor)]
	for id in actor["definition"]["art_ids"]:
		options.append(_action_option("art/" + id, "art", _catalog["arts"][id], actor))
	if _lynx != null:
		for id in _lynx.link_art_ids(_actor_id):
			var art := _lynx.link_art(id)
			var option := _action_option("link_art/" + id, "link_art", art["action"], actor)
			option["link_gauge_cost"] = art["gauge_cost"]
			option["reason"] = _lynx.link_art_reason(_actor_id, art, option["reason"])
			option["enabled"] = option["reason"] == null
			options.append(option)
	options.append(_option("guard", "guard", "防御", "none", []))
	var item_ids: Array = _catalog["items"].keys()
	item_ids.sort()
	for id in item_ids:
		options.append(_action_option("item/" + id, "item", _catalog["items"][id], actor, _inventory.get(id, 0)))

	var reserves := _living(_reserve_ids())
	options.append(_option("swap", "swap", "交代", "choose_one", reserves, "no_reserve" if reserves.is_empty() else null))
	var escape_reason: Variant = null if _formation["escape_allowed"] else "escape_forbidden"
	options.append(_option("escape", "escape", "逃走", "none", [], escape_reason))
	if _lynx != null:
		for option in options:
			if option["kind"] != "link_art":
				option["link_gauge_cost"] = null
	return options


func _option(
		id: String, kind: String, label: String, mode: String, targets: Array, reason: Variant = null
) -> Dictionary:
	return {
		"option_id": id, "kind": kind, "label": label, "target_mode": mode, "target_ids": targets,
		"ap_cost": 0, "item_count": null, "enabled": reason == null, "reason": reason,
	}


func _action_option(
		id: String, kind: String, definition: Dictionary, actor: Dictionary, stock: Variant = null
) -> Dictionary:
	var spec: Dictionary = definition["target"]
	var targets := _targets(spec, actor["side"])
	var mode := "automatic" if spec["scope"] == "all" or spec["side"] == "self" else "choose_one"
	var reason: Variant = null
	if actor["ap"] < definition["ap_cost"]:
		reason = "no_ap"
	elif stock != null and stock == 0:
		reason = "out_of_stock"
	elif targets.is_empty():
		reason = "no_target"
	var option := _option(id, kind, definition["name"], mode, targets, reason)
	option["ap_cost"] = definition["ap_cost"]
	option["item_count"] = stock
	return option


func _targets(spec: Dictionary, side: String) -> Array:
	if spec["side"] == "self":
		return [_actor_id]
	var target_party: bool = (side == "party") == (spec["side"] == "ally")
	var slots := _active_slots if target_party else _enemy_order
	var want_ko: bool = spec["condition"] == "ko"
	var targets: Array = []
	for id in slots:
		if id != null and (_units[id]["hp"] == 0) == want_ko:
			targets.append(id)
	return targets


func _reserve_ids() -> Array:
	var reserves: Array = []
	for id in _party_order:
		if id not in _active_slots:
			reserves.append(id)
	return reserves


func _living(ids: Array) -> Array:
	var living: Array = []
	for id in ids:
		if id != null and _units[id]["hp"] > 0:
			living.append(id)
	return living


func _resolve(events: Array) -> void:
	var option: Dictionary = _pending["option"]
	var targets: Array = _pending["targets"]
	var actor: Dictionary = _units[_actor_id]
	var ap_before: int = actor["ap"]
	actor["ap"] -= option["ap_cost"]
	var action := {
		"kind": option["kind"], "label": option["label"], "ap_spent": option["ap_cost"],
		"actor_ap_before": ap_before, "actor_ap_after_cost": actor["ap"],
		"item_id": null, "item_spent": 0, "targets": [], "guard_applied": false,
		"swap_in_id": null, "escape_succeeded": null,
	}
	match option["kind"]:
		"attack", "art", "item", "link_art":
			var definition: Dictionary
			var power_multiplier := 1.0
			if option["kind"] == "link_art":
				var link_art := _lynx.link_art(option["option_id"].trim_prefix("link_art/"))
				_lynx.pay_link_cost(_actor_id, link_art["gauge_cost"], events, _emit)
				power_multiplier = _lynx.power_multiplier(_actor_id, link_art)
				definition = link_art["action"]
			else:
				definition = _pay_and_get_definition(actor, option, action)
			for id in targets:
				var target: Dictionary = _units[id]
				var multiplier := power_multiplier
				if (id == _linked_part.get("core_id") and _round % 2 == 1 and _part_operational()
						and _linked_part["kind"] == "interference"):
					multiplier *= _linked_part["damage_multiplier"]
				action["targets"].append(Effects.apply(
					id, actor, target, definition["effect"], _catalog["damage_defaults"], _roll, multiplier
				))
				if target["hp"] == 0:
					_turn_order.erase(id)
		"guard":
			actor["guarding"] = true
			action["guard_applied"] = true
		"swap":
			_active_slots[_active_slots.find(_actor_id)] = targets[0]
			action["swap_in_id"] = targets[0]
		"escape":
			action["escape_succeeded"] = Effects.escape_succeeds(
				Effects.total_strength(_living(_active_slots), _units),
				Effects.total_strength(_living(_enemy_order), _units), _roll
			)
	_pending = {"escaped": action["escape_succeeded"] == true}
	_phase = "after_action"
	_emit(events, "action_resolved", _actor_id, action)
	if _lynx != null:
		_lynx.after_resolve(_actor_id, option["option_id"], action, _round, events, _emit)


func _pay_and_get_definition(actor: Dictionary, option: Dictionary, action: Dictionary) -> Dictionary:
	var id: String = option["option_id"]
	match option["kind"]:
		"art":
			return _catalog["arts"][id.trim_prefix("art/")]
		"item":
			var item_id := id.trim_prefix("item/")
			_inventory[item_id] -= 1
			action["item_id"] = item_id
			action["item_spent"] = 1
			return _catalog["items"][item_id]
		_:
			return _pending.get("definition", actor["definition"]["attack"])


func _after_action(events: Array) -> void:
	var escaped: bool = _pending["escaped"]
	_pending = {}
	_actor_id = null

	if escaped:
		_finish("escaped", events)
	elif _living(_party_order).is_empty():
		_finish("defeat", events)
	elif _living(_enemy_order).is_empty() or _only_detached_part_remains():
		_finish("victory", events)
	elif _living(_active_slots).is_empty():
		var reserves := _living(_reserve_ids())
		for index in range(4):
			_active_slots[index] = reserves[index] if index < reserves.size() else null
		_turn_order.clear()
		_phase = "round_start"
		_emit(events, "reinforcements", null, {"active_slots": _active_slots.duplicate()})
	else:
		_phase = "round_start" if _turn_order.is_empty() else "turn_start"


func _only_detached_part_remains() -> bool:
	if _linked_part.is_empty():
		return false
	return _living(_enemy_order) == [_linked_part["part_id"]]


func _finish(outcome: String, events: Array) -> void:
	var vitals := {}
	var exp_by_id := {}
	var exp_total := 0
	if outcome == "victory":
		for id in _enemy_order:
			exp_total += _units[id]["definition"]["exp"]
	for id in _party_order:
		vitals[id] = {"hp": _units[id]["hp"], "ap": _units[id]["ap"]}
		if outcome == "victory":
			exp_by_id[id] = exp_total
	_result = {
		"battle_id": _battle_id, "attempt": _attempt, "outcome": outcome,
		"party_vitals": vitals, "inventory": _inventory.duplicate(), "rewards": {"character_exp": exp_by_id},
		"available_actions": ["retry", "load_checkpoint"] if outcome == "defeat" else ["return"],
	}
	if _lynx != null:
		_result["lynx"] = _lynx.result(outcome, _party_order)
	_turn_order.clear()
	_phase = "finished"
	_emit(events, "battle_ended", null, {"outcome": outcome})
