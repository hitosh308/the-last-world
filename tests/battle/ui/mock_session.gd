extends RefCounted
## Scripted UI fixture. Damage, healing and escape outcomes are demonstration values.

const DEFINITIONS := {
	"rowan": ["Rowan", "Cinder", 44, 10, 5],
	"mira": ["Mira", "Dew", 32, 16, 9],
	"lena": ["Lena", "Fern", 36, 8, 1],
	"toma": ["Toma", "Boulder", 40, 7, 3],
	"sera": ["Sera", "Mist", 28, 15, 11],
	"nilo": ["Nilo", "Flint", 30, 10, 0],
}

var submit_calls := 0
var advance_calls := 0
var reject_next := false
var _scenario: String
var _state: Dictionary
var _party: Array[String] = []
var _inventory := {"salts": 0, "tonic": 2}
var _selected: Dictionary
var _target: Variant
var _event_seq := 0
var _escaped := false


func _init(scenario := "patrol", attempt := 1) -> void:
	_scenario = scenario
	var slots: Array = ["rowan", "mira", null, null]
	var reserves: Array = []
	var enemy_order: Array = ["fox_a"]
	var name_text := "Mire Fox"
	var units := {"fox_a": _enemy("Mire Fox", 24)}
	if scenario == "formation":
		slots = ["rowan", "mira", "lena", "toma"]
		reserves = ["sera", "nilo"]
		enemy_order = ["warden", "fox_a", "fox_b"]
		units["warden"] = _enemy("Gate Warden", 75)
		units["fox_b"] = _enemy("Mire Fox", 24)
		name_text = "Gate Warden"
		_inventory["salts"] = 1
	elif scenario == "last_stand":
		reserves = ["sera"]
		enemy_order = ["fox_a", "fox_b"]
		units["fox_b"] = _enemy("Mire Fox", 24)
		name_text = "Relay Ambush"
	for id: Variant in slots + reserves:
		if id == null:
			continue
		_party.append(id)
		var info: Array = DEFINITIONS[id]
		var hp: int = info[2]
		if id == "mira":
			hp = 26
		if scenario == "last_stand":
			hp = 2
		units[id] = {"name": info[0], "side": "party", "lynx_name": info[1],
			"hp": hp, "max_hp": info[2], "ap": info[4], "max_ap": info[3],
			"ko": false, "guarding": false}
	_state = {
		"battle_id": "mock-" + scenario, "attempt": attempt, "revision": 0,
		"encounter_name": name_text, "encounter_kind": "random" if scenario == "patrol" else "fixed",
		"phase": "round_start", "round": 0, "actor_id": null, "units": units,
		"active_slots": slots, "enemy_order": enemy_order, "reserve_ids": reserves,
		"turn_order": [], "request": null, "outcome": null,
	}


func get_snapshot() -> Dictionary:
	return _state.duplicate(true)


func submit(intent: Dictionary) -> Dictionary:
	submit_calls += 1
	var types := {"battle_id": TYPE_STRING, "attempt": TYPE_INT, "request_id": TYPE_STRING,
		"actor_id": TYPE_STRING, "option_id": TYPE_STRING}
	for key: String in types:
		if typeof(intent.get(key)) != types[key]:
			return _error("invalid_intent", key)
	if not intent.has("selected_target_id") or typeof(intent["selected_target_id"]) not in [TYPE_NIL, TYPE_STRING]:
		return _error("invalid_intent", "selected_target_id")
	var request: Variant = _state["request"]
	if request == null or intent["battle_id"] != _state["battle_id"] or intent["attempt"] != _state["attempt"]:
		return _error("stale_request", "request_id")
	if intent["request_id"] != request["request_id"] or intent["actor_id"] != request["actor_id"]:
		return _error("stale_request", "request_id")
	if reject_next:
		reject_next = false
		return _error("stale_request", "request_id")
	for option: Dictionary in request["options"]:
		if option["option_id"] != intent["option_id"]:
			continue
		if not option["enabled"]:
			return _error("option_disabled", "option_id")
		var target: Variant = intent["selected_target_id"]
		if option["target_mode"] == "choose_one":
			if target not in option["target_ids"]:
				return _error("invalid_target", "selected_target_id")
		elif target != null:
			return _error("invalid_target", "selected_target_id")
		_selected = option
		_target = target
		_state["request"] = null
		_state["phase"] = "resolve"
		return _reply([])
	return _error("unknown_option", "option_id")


func advance() -> Dictionary:
	advance_calls += 1
	match _state["phase"]:
		"round_start":
			return _round_start()
		"turn_start":
			return _turn_start()
		"resolve":
			return _resolve()
		"after_action":
			return _after_action()
	return _error("invalid_phase", null)


func get_result() -> Variant:
	if _state["phase"] != "finished":
		return null
	var hp_ap := {}
	var exp := {}
	var outcome: String = _state["outcome"]
	for id: String in _party:
		var unit: Dictionary = _state["units"][id]
		hp_ap[id] = {"hp": unit["hp"], "ap": unit["ap"]}
		if outcome == "victory":
			exp[id] = 36 if _scenario == "formation" else 8
	return {"battle_id": _state["battle_id"], "attempt": _state["attempt"], "outcome": outcome,
		"party_vitals": hp_ap, "inventory": _inventory.duplicate(), "rewards": {"character_exp": exp},
		"available_actions": ["retry", "load_checkpoint"] if outcome == "defeat" else ["return"]}


func _round_start() -> Dictionary:
	var first_order: Array
	match _scenario:
		"formation":
			first_order = ["mira", "rowan", "warden", "lena", "fox_a", "toma", "fox_b", "sera", "nilo"]
		"last_stand":
			first_order = ["fox_a", "fox_b", "rowan", "mira", "sera"]
		_:
			first_order = ["rowan", "mira", "fox_a"]
	var available := _living(_state["active_slots"]) + _living(_state["enemy_order"])
	var order := first_order.filter(func(id: String) -> bool: return id in available)
	_state["round"] += 1
	_state["turn_order"] = order
	_state["phase"] = "turn_start"
	return _reply([_event("round_started", null, {"order": order})])


func _turn_start() -> Dictionary:
	var actor: String = _state["turn_order"].pop_front()
	_state["actor_id"] = actor
	var unit: Dictionary = _state["units"][actor]
	var events := []
	if unit["guarding"]:
		unit["guarding"] = false
		events.append(_event("guard_expired", actor))
	events.append(_event("turn_started", actor))
	if unit["side"] == "enemy":
		_selected = _option("attack", "attack", "Strike", "choose_one", [])
		_target = _living(_state["active_slots"])[0]
		_state["phase"] = "resolve"
	else:
		var request_id := "%s:%d:%d" % [_state["battle_id"], _state["attempt"], _state["revision"] + 1]
		_state["request"] = {"request_id": request_id, "actor_id": actor, "options": _options(actor)}
		_state["phase"] = "awaiting_command"
	return _reply(events)


func _options(actor: String) -> Array:
	var foes := _living(_state["enemy_order"])
	var allies := _living(_state["active_slots"])
	var reserves := _living(_state["reserve_ids"])
	var fallen := []
	for id: Variant in _state["active_slots"]:
		if id != null and id not in allies:
			fallen.append(id)
	var ap: int = _state["units"][actor]["ap"]
	var options := [_option("attack", "attack", "Strike", "choose_one", foes)]
	if actor in ["rowan", "nilo"]:
		options.append(_option("art/ember", "art", "火花", "choose_one", foes, 3, null,
			"no_ap" if ap < 3 else null))
	elif actor in ["mira", "sera"]:
		options.append(_option("art/mend", "art", "手当て", "choose_one", allies, 3, null,
			"no_ap" if ap < 3 else null))
		if actor == "mira":
			options.append(_option("art/pulse", "art", "波動", "automatic", foes, 5, null,
				"no_ap" if ap < 5 else null))
			options.append(_option("art/focus", "art", "集中", "automatic", [actor], 3, null,
				"no_ap" if ap < 3 else null))
	options.append(_option("guard", "guard", "Guard", "none", []))
	options.append(_option("item/salts", "item", "蘇生薬", "choose_one", fallen, 0, _inventory["salts"],
		"out_of_stock" if _inventory["salts"] == 0 else ("no_target" if fallen.is_empty() else null)))
	options.append(_option("item/tonic", "item", "薬草", "choose_one", allies, 0, _inventory["tonic"],
		"out_of_stock" if _inventory["tonic"] == 0 else null))
	options.append(_option("swap", "swap", "Swap", "choose_one", reserves, 0, null,
		"no_reserve" if reserves.is_empty() else null))
	options.append(_option("escape", "escape", "Escape", "none", [], 0, null,
		null if _scenario == "patrol" else "escape_forbidden"))
	return options


func _option(id: String, kind: String, label: String, mode: String, ids: Array, ap := 0,
		count: Variant = null, reason: Variant = null) -> Dictionary:
	return {"option_id": id, "kind": kind, "label": label, "ap_cost": ap, "item_count": count,
		"enabled": reason == null, "reason": reason, "target_mode": mode, "target_ids": ids}


func _resolve() -> Dictionary:
	var actor: String = _state["actor_id"]
	var unit: Dictionary = _state["units"][actor]
	var before_ap: int = unit["ap"]
	var payment: int = _selected["ap_cost"]
	unit["ap"] -= payment
	var action := {
		"kind": _selected["kind"], "label": _selected["label"], "ap_spent": payment,
		"actor_ap_before": before_ap, "actor_ap_after_cost": unit["ap"],
		"item_id": null, "item_spent": 0, "targets": [], "guard_applied": false,
		"swap_in_id": null, "escape_succeeded": null,
	}
	match _selected["option_id"]:
		"attack", "art/ember":
			if unit["side"] == "enemy":
				var hp: int = _state["units"][_target]["hp"]
				var scripted_hp := 0 if _scenario == "last_stand" else maxi(0, hp - 8)
				action["targets"].append(_effect(_target, scripted_hp))
			elif _scenario == "patrol":
				action["targets"].append(_effect(_target, 0, -1, true, true))
			else:
				var hp: int = _state["units"][_target]["hp"]
				action["targets"].append(_effect(_target, maxi(0, hp - 12)))
		"art/focus":
			# Mirrors recovery.json on Mira's first turn (9 -> 6 -> 16).
			action["targets"].append(_effect(actor, unit["hp"], 16))
		"art/pulse":
			for id: String in _selected["target_ids"]:
				var hp: int = _state["units"][id]["hp"]
				var hit := id != "fox_b"
				action["targets"].append(_effect(id, maxi(0, hp - 14) if hit else hp, -1, hit))
		"art/mend", "item/tonic", "item/salts":
			var target: Dictionary = _state["units"][_target]
			var hp: int = mini(target["max_hp"], target["hp"] + 12)
			action["targets"].append(_effect(_target, hp))
			if _selected["kind"] == "item":
				var item_id: String = _selected["option_id"].get_slice("/", 1)
				_inventory[item_id] -= 1
				action["item_id"] = item_id
				action["item_spent"] = 1
		"guard":
			unit["guarding"] = true
			action["guard_applied"] = true
		"swap":
			var slots: Array = _state["active_slots"]
			slots[slots.find(actor)] = _target
			_state["reserve_ids"] = _party.filter(func(id: String) -> bool: return id not in slots)
			action["swap_in_id"] = _target
		"escape":
			action["escape_succeeded"] = true
			_escaped = true
	_state["phase"] = "after_action"
	return _reply([_event("action_resolved", actor, action)])


func _effect(id: String, hp: int, ap := -1, hit := true, critical := false) -> Dictionary:
	var unit: Dictionary = _state["units"][id]
	var before_hp: int = unit["hp"]
	var before_ap: int = unit["ap"]
	unit["hp"] = hp
	if ap >= 0:
		unit["ap"] = ap
	unit["ko"] = hp == 0
	if unit["ko"]:
		unit["guarding"] = false
		_state["turn_order"].erase(id)
	return {"target_id": id, "hit": hit, "critical": critical, "hp_before": before_hp,
		"hp_after": hp, "ap_before": before_ap, "ap_after": unit["ap"]}


func _after_action() -> Dictionary:
	_state["actor_id"] = null
	var events := []
	var outcome: Variant = "escaped" if _escaped else null
	if outcome == null:
		if _living(_party).is_empty():
			outcome = "defeat"
		elif _living(_state["enemy_order"]).is_empty():
			outcome = "victory"
	if outcome != null:
		_state["phase"] = "finished"
		_state["outcome"] = outcome
		_state["turn_order"] = []
		events.append(_event("battle_ended", null, {"outcome": outcome}))
	elif _living(_state["active_slots"]).is_empty():
		# Last Stand's scripted emergency deployment.
		_state["active_slots"] = ["sera", null, null, null]
		_state["reserve_ids"] = ["rowan", "mira"]
		_state["turn_order"] = []
		_state["phase"] = "round_start"
		events.append(_event("reinforcements", null, {"active_slots": _state["active_slots"]}))
	else:
		_state["phase"] = "round_start" if _state["turn_order"].is_empty() else "turn_start"
	return _reply(events)


func _living(ids: Array) -> Array:
	return ids.filter(func(id: Variant) -> bool: return id != null and not _state["units"][id]["ko"])


func _event(kind: String, actor: Variant, data := {}) -> Dictionary:
	_event_seq += 1
	return {"seq": _event_seq, "round": _state["round"], "type": kind, "actor_id": actor, "data": data}


func _reply(events: Array) -> Dictionary:
	_state["revision"] += 1
	return {"ok": true, "snapshot": get_snapshot(), "events": events.duplicate(true), "error": null}


func _error(code: String, path: Variant) -> Dictionary:
	return {"ok": false, "snapshot": get_snapshot(), "events": [],
		"error": {"code": code, "message": code, "path": path}}


func _enemy(enemy_name: String, hp: int) -> Dictionary:
	return {"name": enemy_name, "side": "enemy", "lynx_name": null, "hp": hp,
		"max_hp": hp, "ap": 0, "max_ap": 0, "ko": false, "guarding": false}
